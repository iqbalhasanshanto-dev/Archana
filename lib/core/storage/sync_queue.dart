import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

/// Kind of encrypted entity queued for sync.
enum SyncEntityKind {
  vaultItem('vault_item'),
  folder('folder');

  const SyncEntityKind(this.wireValue);
  final String wireValue;

  static SyncEntityKind fromWire(String value) {
    return SyncEntityKind.values.firstWhere(
      (e) => e.wireValue == value,
      orElse: () => throw FormatException('Unknown SyncEntityKind: $value'),
    );
  }
}

/// Mutation operation queued for Cloudflare D1 sync.
enum SyncOperation {
  upsert('upsert'),
  delete('delete');

  const SyncOperation(this.wireValue);
  final String wireValue;

  static SyncOperation fromWire(String value) {
    return SyncOperation.values.firstWhere(
      (e) => e.wireValue == value,
      orElse: () => throw FormatException('Unknown SyncOperation: $value'),
    );
  }
}

/// Row stored in `sync_outbox`.
final class SyncOutboxEntry {
  const SyncOutboxEntry({
    required this.id,
    required this.entityKind,
    required this.entityId,
    required this.operation,
    required this.baseVersion,
    required this.createdAt,
    required this.attempts,
    this.lastError,
  });

  final String id;
  final SyncEntityKind entityKind;
  final String entityId;
  final SyncOperation operation;
  final int baseVersion;
  final DateTime createdAt;
  final int attempts;
  final String? lastError;
}

/// Offline mutation outbox backed by the `sync_outbox` SQLCipher table.
final class SyncQueue {
  SyncQueue(this._requireDb, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final Database Function() _requireDb;
  final Uuid _uuid;

  /// Enqueues (or coalesces) an upsert mutation for [entityId].
  void enqueueUpsert({
    required SyncEntityKind entityKind,
    required String entityId,
    required int baseVersion,
    DateTime? now,
  }) {
    _enqueue(
      entityKind: entityKind,
      entityId: entityId,
      operation: SyncOperation.upsert,
      baseVersion: baseVersion,
      now: now,
    );
  }

  /// Enqueues (or coalesces) a tombstone deletion mutation for [entityId].
  void enqueueDelete({
    required SyncEntityKind entityKind,
    required String entityId,
    required int baseVersion,
    DateTime? now,
  }) {
    _enqueue(
      entityKind: entityKind,
      entityId: entityId,
      operation: SyncOperation.delete,
      baseVersion: baseVersion,
      now: now,
    );
  }

  void _enqueue({
    required SyncEntityKind entityKind,
    required String entityId,
    required SyncOperation operation,
    required int baseVersion,
    DateTime? now,
  }) {
    final db = _requireDb();
    final ts = (now ?? DateTime.now().toUtc()).millisecondsSinceEpoch;

    // Coalesce any pending outbox entry for the same entity while preserving
    // the earliest known baseVersion if an unpushed upsert/delete existed.
    final existing = db.select(
      'SELECT id, base_version FROM sync_outbox '
      'WHERE entity_kind = ? AND entity_id = ?',
      [entityKind.wireValue, entityId],
    );

    if (existing.isNotEmpty) {
      final row = existing.first;
      final existingId = row['id'] as String;
      final existingBaseVersion = (row['base_version'] as int);
      db.execute(
        'UPDATE sync_outbox SET operation = ?, base_version = ?, '
        'created_at = ?, last_error = NULL WHERE id = ?',
        [operation.wireValue, existingBaseVersion, ts, existingId],
      );
      return;
    }

    db.execute(
      'INSERT INTO sync_outbox '
      '(id, entity_kind, entity_id, operation, base_version, created_at, attempts) '
      'VALUES (?, ?, ?, ?, ?, ?, 0)',
      [
        _uuid.v4(),
        entityKind.wireValue,
        entityId,
        operation.wireValue,
        baseVersion,
        ts,
      ],
    );
  }

  /// Lists all pending mutations ordered oldest-first.
  List<SyncOutboxEntry> pendingMutations() {
    final db = _requireDb();
    final rows = db.select(
      'SELECT id, entity_kind, entity_id, operation, base_version, '
      'created_at, attempts, last_error '
      'FROM sync_outbox ORDER BY created_at ASC',
    );
    return rows
        .map(
          (r) => SyncOutboxEntry(
            id: r['id'] as String,
            entityKind: SyncEntityKind.fromWire(r['entity_kind'] as String),
            entityId: r['entity_id'] as String,
            operation: SyncOperation.fromWire(r['operation'] as String),
            baseVersion: r['base_version'] as int,
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              r['created_at'] as int,
              isUtc: true,
            ),
            attempts: r['attempts'] as int,
            lastError: r['last_error'] as String?,
          ),
        )
        .toList();
  }

  /// Returns total pending mutation count.
  int countPending() {
    final db = _requireDb();
    final rows = db.select('SELECT COUNT(*) AS cnt FROM sync_outbox');
    return rows.first['cnt'] as int;
  }

  /// Removes an outbox entry once acknowledged by Cloudflare D1.
  void markSynced(String outboxId) {
    final db = _requireDb();
    db.execute('DELETE FROM sync_outbox WHERE id = ?', [outboxId]);
  }

  /// Records a failed sync attempt for exponential backoff / diagnostics.
  void markFailed(String outboxId, String errorMessage) {
    final db = _requireDb();
    db.execute(
      'UPDATE sync_outbox SET attempts = attempts + 1, last_error = ? '
      'WHERE id = ?',
      [errorMessage, outboxId],
    );
  }
}
