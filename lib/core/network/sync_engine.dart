import 'dart:convert';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../crypto/aead_cipher.dart';
import '../crypto/secure_buffer.dart';
import '../storage/sqlcipher_db.dart';
import '../storage/sync_queue.dart';
import '../storage/vault_models.dart';
import 'api_client.dart';

/// Summary of one full push+pull synchronization cycle.
final class SyncRunResult {
  const SyncRunResult({
    required this.pushedCount,
    required this.pulledCount,
    required this.conflictCount,
    required this.syncCursor,
    required this.syncedAt,
  });

  final int pushedCount;
  final int pulledCount;
  final int conflictCount;
  final int syncCursor;
  final DateTime syncedAt;
}

/// Zero-knowledge bidirectional sync coordinator between [VaultDatabase]
/// (`SQLCipher` + `sync_outbox`) and Cloudflare Workers + D1 ([SyncApiClient]).
final class SyncEngine {
  SyncEngine({
    required this._apiClient,
    required this._cipher,
    Uuid? uuid,
  }) : _uuid = uuid ?? const Uuid();

  static const String metaLastCursor = 'last_sync_cursor';
  static const String metaLastSyncedAt = 'last_synced_at';
  static const int _pushBatchLimit = 50;

  final SyncApiClient _apiClient;
  final AeadCipher _cipher;
  final Uuid _uuid;

  /// Pushes pending outbox mutations, resolves any `409 Conflict` records
  /// locally in plaintext after decryption, and pulls remote delta changes.
  Future<SyncRunResult> synchronize({
    required VaultDatabase db,
    required CloudSession session,
    Future<void> Function(CloudSession updated)? onSessionRefreshed,
  }) async {
    var activeSession = session;
    Future<void> handleRefresh(CloudSession next) async {
      activeSession = next;
      if (onSessionRefreshed != null) {
        await onSessionRefreshed(next);
      }
    }

    var pushedCount = 0;
    var conflictCount = 0;

    // 1. Drain offline outbox in deterministic oldest-first batches.
    final pending = db.syncQueue.pendingMutations();
    for (var i = 0; i < pending.length; i += _pushBatchLimit) {
      final chunk = pending.sublist(
        i,
        (i + _pushBatchLimit).clamp(0, pending.length),
      );
      final entryById = <String, SyncOutboxEntry>{};
      final pushItems = <SyncPushItem>[];

      for (final entry in chunk) {
        final built = await _buildWirePushItem(db: db, entry: entry);
        if (built == null) {
          db.syncQueue.markSynced(entry.id);
          continue;
        }
        entryById[entry.entityId] = entry;
        pushItems.add(built);
      }

      if (pushItems.isEmpty) continue;

      final pushRes = await _apiClient.pushBatch(
        session: activeSession,
        items: pushItems,
        onSessionRefreshed: handleRefresh,
      );

      for (final applied in pushRes.applied) {
        final entry = entryById[applied.id];
        if (entry == null) continue;
        _applyAckVersion(
          db: db,
          entry: entry,
          newVersion: applied.version,
          serverUpdatedAtMs: applied.updatedAt,
        );
        db.syncQueue.markSynced(entry.id);
        pushedCount++;
      }

      for (final conflict in pushRes.conflicts) {
        final entry = entryById[conflict.id];
        if (entry == null) continue;
        await _resolveConflictLocally(
          db: db,
          entry: entry,
          serverItem: conflict.serverItem,
        );
        conflictCount++;
      }
    }

    // Re-drain once if conflict resolution re-queued a winning local record
    // or newly split conflict copy.
    final followUp = db.syncQueue.pendingMutations();
    if (followUp.isNotEmpty) {
      final retryItems = <SyncPushItem>[];
      final entryById = <String, SyncOutboxEntry>{};
      for (final entry in followUp) {
        final built = await _buildWirePushItem(db: db, entry: entry);
        if (built == null) {
          db.syncQueue.markSynced(entry.id);
          continue;
        }
        entryById[entry.entityId] = entry;
        retryItems.add(built);
      }
      if (retryItems.isNotEmpty) {
        final pushRes = await _apiClient.pushBatch(
          session: activeSession,
          items: retryItems,
          onSessionRefreshed: handleRefresh,
        );
        for (final applied in pushRes.applied) {
          final entry = entryById[applied.id];
          if (entry == null) continue;
          _applyAckVersion(
            db: db,
            entry: entry,
            newVersion: applied.version,
            serverUpdatedAtMs: applied.updatedAt,
          );
          db.syncQueue.markSynced(entry.id);
          pushedCount++;
        }
      }
    }

    // 2. Pull delta changes since last cursor.
    var cursor = int.tryParse(db.getMetadata(metaLastCursor) ?? '0') ?? 0;
    var pulledCount = 0;
    final stillPendingIds =
        db.syncQueue.pendingMutations().map((e) => e.entityId).toSet();

    var hasMore = true;
    while (hasMore) {
      final pullRes = await _apiClient.pullDelta(
        session: activeSession,
        sinceCursor: cursor,
        onSessionRefreshed: handleRefresh,
      );

      for (final remote in pullRes.items) {
        // Avoid clobbering records that still have an unpushed local change.
        if (stillPendingIds.contains(remote.id)) continue;
        await _applyRemoteItem(db: db, remote: remote);
        pulledCount++;
      }

      cursor = pullRes.serverTime;
      hasMore = pullRes.hasMore;
    }

    final now = DateTime.now().toUtc();
    db.setMetadata(metaLastCursor, cursor.toString());
    db.setMetadata(metaLastSyncedAt, now.millisecondsSinceEpoch.toString());

    return SyncRunResult(
      pushedCount: pushedCount,
      pulledCount: pulledCount,
      conflictCount: conflictCount,
      syncCursor: cursor,
      syncedAt: now,
    );
  }

  Future<SyncPushItem?> _buildWirePushItem({
    required VaultDatabase db,
    required SyncOutboxEntry entry,
  }) async {
    final targetVersion = entry.baseVersion + 1;
    final aad = AeadCipher.buildRecordAad(
      itemUuid: entry.entityId,
      itemType: entry.entityKind.wireValue,
      schemaVersion: kVaultRecordSchemaVersion,
      syncVersion: targetVersion,
    );

    if (entry.entityKind == SyncEntityKind.folder) {
      final folder = db.getFolder(entry.entityId, includeDeleted: true);
      if (folder == null) return null;
      final wireFolder = folder.copyWith(
        syncVersion: targetVersion,
        isDeleted: entry.operation == SyncOperation.delete || folder.isDeleted,
      );
      final payload = await db.runWithVaultKey((SecureBuffer vk) async {
        final plain =
            Uint8List.fromList(utf8.encode(wireFolder.toCanonicalJson()));
        try {
          return _cipher.encrypt(plaintext: plain, key: vk, aad: aad);
        } finally {
          plain.fillRange(0, plain.length, 0);
        }
      });
      return SyncPushItem(
        id: entry.entityId,
        itemKind: SyncEntityKind.folder,
        payload: payload,
        baseVersion: entry.baseVersion,
        deleted: wireFolder.isDeleted,
      );
    }

    final item = db.getItem(entry.entityId, includeDeleted: true);
    if (item == null) return null;
    final wireItem = item.withSyncState(
      syncVersion: targetVersion,
      isDeleted: entry.operation == SyncOperation.delete || item.isDeleted,
    );
    final payload = await db.runWithVaultKey((SecureBuffer vk) async {
      final plain = Uint8List.fromList(utf8.encode(wireItem.toCanonicalJson()));
      try {
        return _cipher.encrypt(plaintext: plain, key: vk, aad: aad);
      } finally {
        plain.fillRange(0, plain.length, 0);
      }
    });
    return SyncPushItem(
      id: entry.entityId,
      itemKind: SyncEntityKind.vaultItem,
      payload: payload,
      baseVersion: entry.baseVersion,
      deleted: wireItem.isDeleted,
    );
  }

  void _applyAckVersion({
    required VaultDatabase db,
    required SyncOutboxEntry entry,
    required int newVersion,
    required int serverUpdatedAtMs,
  }) {
    final serverUpdatedAt =
        DateTime.fromMillisecondsSinceEpoch(serverUpdatedAtMs, isUtc: true);
    if (entry.entityKind == SyncEntityKind.folder) {
      final folder = db.getFolder(entry.entityId, includeDeleted: true);
      if (folder == null) return;
      db.putFolder(
        folder.copyWith(
          syncVersion: newVersion,
          updatedAt: serverUpdatedAt,
        ),
        enqueueSync: false,
      );
      return;
    }

    final item = db.getItem(entry.entityId, includeDeleted: true);
    if (item == null) return;
    db.putItem(
      item.withSyncState(
        syncVersion: newVersion,
        updatedAt: serverUpdatedAt,
      ),
      enqueueSync: false,
    );
  }

  Future<void> _resolveConflictLocally({
    required VaultDatabase db,
    required SyncOutboxEntry entry,
    required RemoteEncryptedItem serverItem,
  }) async {
    final serverUpdatedAt = DateTime.fromMillisecondsSinceEpoch(
      serverItem.updatedAt,
      isUtc: true,
    );

    if (serverItem.itemKind == SyncEntityKind.folder) {
      final remoteFolder = await _decryptRemoteFolder(db, serverItem);
      db.putFolder(
        remoteFolder.copyWith(
          syncVersion: serverItem.version,
          isDeleted: serverItem.deleted,
          updatedAt: serverUpdatedAt,
        ),
        enqueueSync: false,
      );
      db.syncQueue.markSynced(entry.id);
      return;
    }

    final remoteItem = await _decryptRemoteVaultItem(db, serverItem);
    final localItem = db.getItem(entry.entityId, includeDeleted: true);

    if (localItem == null || localItem.isDeleted || remoteItem.isDeleted) {
      // Accept server state cleanly if either side deleted or missing locally.
      db.putItem(
        remoteItem.withSyncState(
          syncVersion: serverItem.version,
          isDeleted: serverItem.deleted,
          updatedAt: serverUpdatedAt,
        ),
        enqueueSync: false,
      );
      db.syncQueue.markSynced(entry.id);
      return;
    }

    // Both devices edited the same item concurrently: keep newest timestamp as
    // primary, and preserve the older/losing active edit as a local conflict
    // copy queued under a fresh UUID so zero user credentials are lost.
    if (localItem.updatedAt.isAfter(remoteItem.updatedAt)) {
      db.putItem(
        localItem.withSyncState(syncVersion: serverItem.version),
        enqueueSync: false,
      );
      db.syncQueue.markSynced(entry.id);
      db.syncQueue.enqueueUpsert(
        entityKind: SyncEntityKind.vaultItem,
        entityId: localItem.id,
        baseVersion: serverItem.version,
      );
      final conflictCopy = _cloneWithNewId(
        remoteItem,
        newId: _uuid.v4(),
        suffix: ' (conflict copy)',
      );
      db.putItem(conflictCopy, enqueueSync: true);
    } else {
      db.putItem(
        remoteItem.withSyncState(
          syncVersion: serverItem.version,
          isDeleted: serverItem.deleted,
          updatedAt: serverUpdatedAt,
        ),
        enqueueSync: false,
      );
      db.syncQueue.markSynced(entry.id);
      final conflictCopy = _cloneWithNewId(
        localItem,
        newId: _uuid.v4(),
        suffix: ' (conflict copy)',
      );
      db.putItem(conflictCopy, enqueueSync: true);
    }
  }

  Future<void> _applyRemoteItem({
    required VaultDatabase db,
    required RemoteEncryptedItem remote,
  }) async {
    final serverUpdatedAt =
        DateTime.fromMillisecondsSinceEpoch(remote.updatedAt, isUtc: true);
    if (remote.itemKind == SyncEntityKind.folder) {
      final folder = await _decryptRemoteFolder(db, remote);
      db.putFolder(
        folder.copyWith(
          syncVersion: remote.version,
          isDeleted: remote.deleted,
          updatedAt: serverUpdatedAt,
        ),
        enqueueSync: false,
      );
      return;
    }

    final item = await _decryptRemoteVaultItem(db, remote);
    db.putItem(
      item.withSyncState(
        syncVersion: remote.version,
        isDeleted: remote.deleted,
        updatedAt: serverUpdatedAt,
      ),
      enqueueSync: false,
    );
  }

  Future<Folder> _decryptRemoteFolder(
    VaultDatabase db,
    RemoteEncryptedItem remote,
  ) async {
    final aad = AeadCipher.buildRecordAad(
      itemUuid: remote.id,
      itemType: SyncEntityKind.folder.wireValue,
      schemaVersion: kVaultRecordSchemaVersion,
      syncVersion: remote.version,
    );
    return db.runWithVaultKey((SecureBuffer vk) async {
      final plain = _cipher.decrypt(
        payload: remote.toEncryptedPayload(),
        key: vk,
        aad: aad,
      );
      try {
        final json = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
        return Folder.fromJson(json);
      } finally {
        plain.fillRange(0, plain.length, 0);
      }
    });
  }

  Future<VaultItem> _decryptRemoteVaultItem(
    VaultDatabase db,
    RemoteEncryptedItem remote,
  ) async {
    final aad = AeadCipher.buildRecordAad(
      itemUuid: remote.id,
      itemType: SyncEntityKind.vaultItem.wireValue,
      schemaVersion: kVaultRecordSchemaVersion,
      syncVersion: remote.version,
    );
    return db.runWithVaultKey((SecureBuffer vk) async {
      final plain = _cipher.decrypt(
        payload: remote.toEncryptedPayload(),
        key: vk,
        aad: aad,
      );
      try {
        final json = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
        return VaultItem.fromJson(json);
      } finally {
        plain.fillRange(0, plain.length, 0);
      }
    });
  }

  VaultItem _cloneWithNewId(
    VaultItem source, {
    required String newId,
    required String suffix,
  }) {
    final json = Map<String, dynamic>.from(source.toJson());
    json['id'] = newId;
    json['name'] = '${source.name}$suffix';
    json['syncVersion'] = 0;
    json['isDeleted'] = false;
    json['updatedAt'] = DateTime.now().toUtc().millisecondsSinceEpoch;
    return VaultItem.fromJson(json);
  }
}
