import 'dart:convert';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import '../crypto/aead_cipher.dart';
import '../crypto/key_hierarchy.dart';
import '../crypto/secure_buffer.dart';
import 'sync_queue.dart';
import 'vault_models.dart';

/// Encrypted SQLite database backed by SQLCipher (`sqlite3` + `sqlcipher` hook)
/// with per-record XChaCha20-Poly1305 AEAD payloads.
final class VaultDatabase {
  VaultDatabase({
    required String dbPath,
    required AeadCipher cipher,
    required KeyHierarchy keyHierarchy,
  }) : this._(dbPath, cipher, keyHierarchy);

  VaultDatabase._(this.dbPath, this._cipher, this._keyHierarchy) {
    syncQueue = SyncQueue(_requireDb);
  }

  static const String _folderAadType = 'folder';
  static const String _activityAadType = 'activity';

  final String dbPath;
  final AeadCipher _cipher;
  final KeyHierarchy _keyHierarchy;

  late final SyncQueue syncQueue;

  Database? _db;
  SecureBuffer? _vaultKey;
  SecureBuffer? _localDbKey;

  bool get isUnlocked => _db != null && _vaultKey != null;

  Database _requireDb() {
    final db = _db;
    if (db == null || _vaultKey == null) {
      throw StateError('VaultDatabase is locked.');
    }
    return db;
  }

  SecureBuffer _requireVaultKey() {
    final vk = _vaultKey;
    if (vk == null || vk.isWiped) {
      throw StateError('VaultDatabase is locked.');
    }
    return vk;
  }

  /// Unlocks (or initializes) the SQLCipher database using [vaultKey].
  ///
  /// Derives `LocalDBKey` via HKDF-SHA256 from [vaultKey], verifies SQLCipher is
  /// active, applies the raw 256-bit `PRAGMA key`, and runs schema migrations.
  Future<void> unlock(SecureBuffer vaultKey) async {
    if (isUnlocked) return;

    final vkCopy = vaultKey.clone();
    final dbKey = await _keyHierarchy.deriveLocalDbKeyFromVaultKey(vkCopy);

    Database? db;
    try {
      db = sqlite3.open(dbPath);
      final cipherRows = db.select('PRAGMA cipher_version;');
      if (cipherRows.isEmpty ||
          (cipherRows.first.values.first?.toString().isEmpty ?? true)) {
        throw StateError(
          'SQLCipher is not active in the loaded sqlite3 library.',
        );
      }

      final hexKey = dbKey.runUnlocked(_toHex);
      db.execute("PRAGMA key = \"x'$hexKey'\";");
      db.execute('PRAGMA foreign_keys = ON;');

      // Validate key / decrypt header before accepting handle.
      db.select('SELECT count(*) FROM sqlite_master;');
      _createSchema(db);

      _db = db;
      _vaultKey = vkCopy;
      _localDbKey = dbKey;
    } catch (_) {
      db?.close();
      vkCopy.wipe();
      dbKey.wipe();
      rethrow;
    }
  }

  /// Executes [action] with a short-lived clone of the unlocked `VaultKey` and
  /// guarantees the temporary key buffer is wiped before returning.
  Future<T> runWithVaultKey<T>(
    Future<T> Function(SecureBuffer vaultKey) action,
  ) async {
    final vk = _vaultKey;
    if (!isUnlocked || vk == null || vk.isWiped) {
      throw StateError('Vault is locked.');
    }
    final copy = vk.clone();
    try {
      return await action(copy);
    } finally {
      copy.wipe();
    }
  }

  /// Closes the SQLCipher database handle and zeroizes all in-memory keys.
  void lock() {
    _db?.close();
    _db = null;
    _vaultKey?.wipe();
    _vaultKey = null;
    _localDbKey?.wipe();
    _localDbKey = null;
  }

  void _createSchema(Database db) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS vault_metadata (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
    ''');

    db.execute('''
      CREATE TABLE IF NOT EXISTS encrypted_folders (
        id TEXT PRIMARY KEY,
        ciphertext BLOB NOT NULL,
        nonce BLOB NOT NULL,
        schema_version INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 0,
        deleted INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      );
    ''');

    db.execute('''
      CREATE TABLE IF NOT EXISTS encrypted_items (
        id TEXT PRIMARY KEY,
        item_type TEXT NOT NULL,
        ciphertext BLOB NOT NULL,
        nonce BLOB NOT NULL,
        schema_version INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 0,
        deleted INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      );
    ''');

    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_items_type_deleted '
      'ON encrypted_items(item_type, deleted, updated_at);',
    );

    db.execute('''
      CREATE TABLE IF NOT EXISTS activity_log (
        id TEXT PRIMARY KEY,
        ciphertext BLOB NOT NULL,
        nonce BLOB NOT NULL,
        created_at INTEGER NOT NULL
      );
    ''');

    db.execute('''
      CREATE TABLE IF NOT EXISTS sync_outbox (
        id TEXT PRIMARY KEY,
        entity_kind TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        operation TEXT NOT NULL,
        base_version INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        attempts INTEGER NOT NULL DEFAULT 0,
        last_error TEXT
      );
    ''');
  }

  // ---------------------------------------------------------------------------
  // Metadata
  // ---------------------------------------------------------------------------

  void setMetadata(String key, String value) {
    final db = _requireDb();
    db.execute(
      'INSERT INTO vault_metadata (key, value) VALUES (?, ?) '
      'ON CONFLICT(key) DO UPDATE SET value = excluded.value',
      [key, value],
    );
  }

  String? getMetadata(String key) {
    final db = _requireDb();
    final rows = db.select(
      'SELECT value FROM vault_metadata WHERE key = ?',
      [key],
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
  }

  // ---------------------------------------------------------------------------
  // Folders
  // ---------------------------------------------------------------------------

  void putFolder(Folder folder, {bool enqueueSync = true}) {
    final db = _requireDb();
    final vk = _requireVaultKey();

    final aad = AeadCipher.buildRecordAad(
      itemUuid: folder.id,
      itemType: _folderAadType,
      schemaVersion: kVaultRecordSchemaVersion,
      syncVersion: folder.syncVersion,
    );
    final plaintext = Uint8List.fromList(utf8.encode(folder.toCanonicalJson()));
    final encrypted = _cipher.encrypt(plaintext: plaintext, key: vk, aad: aad);
    plaintext.fillRange(0, plaintext.length, 0);

    _runInTransaction(db, () {
      db.execute(
        'INSERT INTO encrypted_folders '
        '(id, ciphertext, nonce, schema_version, sync_version, deleted, updated_at, created_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?) '
        'ON CONFLICT(id) DO UPDATE SET '
        'ciphertext = excluded.ciphertext, '
        'nonce = excluded.nonce, '
        'schema_version = excluded.schema_version, '
        'sync_version = excluded.sync_version, '
        'deleted = excluded.deleted, '
        'updated_at = excluded.updated_at',
        [
          folder.id,
          encrypted.ciphertext,
          encrypted.nonce,
          kVaultRecordSchemaVersion,
          folder.syncVersion,
          folder.isDeleted ? 1 : 0,
          folder.updatedAt.toUtc().millisecondsSinceEpoch,
          folder.createdAt.toUtc().millisecondsSinceEpoch,
        ],
      );

      if (enqueueSync) {
        if (folder.isDeleted) {
          syncQueue.enqueueDelete(
            entityKind: SyncEntityKind.folder,
            entityId: folder.id,
            baseVersion: folder.syncVersion,
          );
        } else {
          syncQueue.enqueueUpsert(
            entityKind: SyncEntityKind.folder,
            entityId: folder.id,
            baseVersion: folder.syncVersion,
          );
        }
      }
    });
  }

  Folder? getFolder(String id, {bool includeDeleted = false}) {
    final db = _requireDb();
    final rows = db.select(
      'SELECT id, ciphertext, nonce, schema_version, sync_version, deleted '
      'FROM encrypted_folders WHERE id = ?',
      [id],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    if (!includeDeleted && (row['deleted'] as int) != 0) return null;
    return _decryptFolderRow(row);
  }

  List<Folder> listFolders({bool includeDeleted = false}) {
    final db = _requireDb();
    final where = includeDeleted ? '' : 'WHERE deleted = 0';
    final rows = db.select(
      'SELECT id, ciphertext, nonce, schema_version, sync_version, deleted '
      'FROM encrypted_folders $where ORDER BY updated_at DESC',
    );
    return rows.map(_decryptFolderRow).toList();
  }

  void deleteFolder(String id, {DateTime? now}) {
    final existing = getFolder(id, includeDeleted: true);
    if (existing == null) return;
    final tombstone = existing.copyWith(
      isDeleted: true,
      updatedAt: (now ?? DateTime.now()).toUtc(),
    );
    putFolder(tombstone, enqueueSync: true);
  }

  Folder _decryptFolderRow(Row row) {
    final vk = _requireVaultKey();
    final aad = AeadCipher.buildRecordAad(
      itemUuid: row['id'] as String,
      itemType: _folderAadType,
      schemaVersion: row['schema_version'] as int,
      syncVersion: row['sync_version'] as int,
    );
    final plainBytes = _cipher.decrypt(
      payload: EncryptedPayload(
        ciphertext: row['ciphertext'] as Uint8List,
        nonce: row['nonce'] as Uint8List,
      ),
      key: vk,
      aad: aad,
    );
    try {
      final json = jsonDecode(utf8.decode(plainBytes)) as Map<String, dynamic>;
      return Folder.fromJson(json);
    } finally {
      plainBytes.fillRange(0, plainBytes.length, 0);
    }
  }

  // ---------------------------------------------------------------------------
  // Vault Items
  // ---------------------------------------------------------------------------

  void putItem(VaultItem item, {bool enqueueSync = true}) {
    final db = _requireDb();
    final vk = _requireVaultKey();

    final aad = AeadCipher.buildRecordAad(
      itemUuid: item.id,
      itemType: item.itemType.wireValue,
      schemaVersion: kVaultRecordSchemaVersion,
      syncVersion: item.syncVersion,
    );
    final plaintext = Uint8List.fromList(utf8.encode(item.toCanonicalJson()));
    final encrypted = _cipher.encrypt(plaintext: plaintext, key: vk, aad: aad);
    plaintext.fillRange(0, plaintext.length, 0);

    _runInTransaction(db, () {
      db.execute(
        'INSERT INTO encrypted_items '
        '(id, item_type, ciphertext, nonce, schema_version, sync_version, deleted, updated_at, created_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) '
        'ON CONFLICT(id) DO UPDATE SET '
        'item_type = excluded.item_type, '
        'ciphertext = excluded.ciphertext, '
        'nonce = excluded.nonce, '
        'schema_version = excluded.schema_version, '
        'sync_version = excluded.sync_version, '
        'deleted = excluded.deleted, '
        'updated_at = excluded.updated_at',
        [
          item.id,
          item.itemType.wireValue,
          encrypted.ciphertext,
          encrypted.nonce,
          kVaultRecordSchemaVersion,
          item.syncVersion,
          item.isDeleted ? 1 : 0,
          item.updatedAt.toUtc().millisecondsSinceEpoch,
          item.createdAt.toUtc().millisecondsSinceEpoch,
        ],
      );

      if (enqueueSync) {
        if (item.isDeleted) {
          syncQueue.enqueueDelete(
            entityKind: SyncEntityKind.vaultItem,
            entityId: item.id,
            baseVersion: item.syncVersion,
          );
        } else {
          syncQueue.enqueueUpsert(
            entityKind: SyncEntityKind.vaultItem,
            entityId: item.id,
            baseVersion: item.syncVersion,
          );
        }
      }
    });
  }

  VaultItem? getItem(String id, {bool includeDeleted = false}) {
    final db = _requireDb();
    final rows = db.select(
      'SELECT id, item_type, ciphertext, nonce, schema_version, sync_version, deleted '
      'FROM encrypted_items WHERE id = ?',
      [id],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    if (!includeDeleted && (row['deleted'] as int) != 0) return null;
    return _decryptItemRow(row);
  }

  List<VaultItem> listItems({
    VaultItemType? type,
    bool includeDeleted = false,
  }) {
    final db = _requireDb();
    final clauses = <String>[];
    final args = <Object?>[];

    if (!includeDeleted) {
      clauses.add('deleted = 0');
    }
    if (type != null) {
      clauses.add('item_type = ?');
      args.add(type.wireValue);
    }

    final where = clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}';
    final rows = db.select(
      'SELECT id, item_type, ciphertext, nonce, schema_version, sync_version, deleted '
      'FROM encrypted_items $where ORDER BY updated_at DESC',
      args,
    );
    return rows.map(_decryptItemRow).toList();
  }

  /// Marks an item as deleted (tombstone) and queues a sync deletion.
  void deleteItem(String id, {DateTime? now}) {
    final existing = getItem(id, includeDeleted: true);
    if (existing == null) return;
    final tombstone = existing.withSyncState(
      isDeleted: true,
      updatedAt: (now ?? DateTime.now()).toUtc(),
    );
    putItem(tombstone, enqueueSync: true);
  }

  VaultItem _decryptItemRow(Row row) {
    final vk = _requireVaultKey();
    final aad = AeadCipher.buildRecordAad(
      itemUuid: row['id'] as String,
      itemType: row['item_type'] as String,
      schemaVersion: row['schema_version'] as int,
      syncVersion: row['sync_version'] as int,
    );
    final plainBytes = _cipher.decrypt(
      payload: EncryptedPayload(
        ciphertext: row['ciphertext'] as Uint8List,
        nonce: row['nonce'] as Uint8List,
      ),
      key: vk,
      aad: aad,
    );
    try {
      final json = jsonDecode(utf8.decode(plainBytes)) as Map<String, dynamic>;
      return VaultItem.fromJson(json);
    } finally {
      plainBytes.fillRange(0, plainBytes.length, 0);
    }
  }

  // ---------------------------------------------------------------------------
  // Activity Log
  // ---------------------------------------------------------------------------

  void logActivity(ActivityEntry entry) {
    final db = _requireDb();
    final vk = _requireVaultKey();
    final aad = AeadCipher.buildRecordAad(
      itemUuid: entry.id,
      itemType: _activityAadType,
      schemaVersion: kVaultRecordSchemaVersion,
      syncVersion: 0,
    );
    final plaintext = Uint8List.fromList(utf8.encode(entry.toCanonicalJson()));
    final encrypted = _cipher.encrypt(plaintext: plaintext, key: vk, aad: aad);
    plaintext.fillRange(0, plaintext.length, 0);

    db.execute(
      'INSERT INTO activity_log (id, ciphertext, nonce, created_at) '
      'VALUES (?, ?, ?, ?)',
      [
        entry.id,
        encrypted.ciphertext,
        encrypted.nonce,
        entry.createdAt.toUtc().millisecondsSinceEpoch,
      ],
    );
  }

  List<ActivityEntry> listActivities({int limit = 100}) {
    final db = _requireDb();
    final vk = _requireVaultKey();
    final rows = db.select(
      'SELECT id, ciphertext, nonce FROM activity_log '
      'ORDER BY created_at DESC LIMIT ?',
      [limit],
    );
    return rows.map((row) {
      final aad = AeadCipher.buildRecordAad(
        itemUuid: row['id'] as String,
        itemType: _activityAadType,
        schemaVersion: kVaultRecordSchemaVersion,
        syncVersion: 0,
      );
      final plainBytes = _cipher.decrypt(
        payload: EncryptedPayload(
          ciphertext: row['ciphertext'] as Uint8List,
          nonce: row['nonce'] as Uint8List,
        ),
        key: vk,
        aad: aad,
      );
      try {
        final json =
            jsonDecode(utf8.decode(plainBytes)) as Map<String, dynamic>;
        return ActivityEntry.fromJson(json);
      } finally {
        plainBytes.fillRange(0, plainBytes.length, 0);
      }
    }).toList();
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  void _runInTransaction(Database db, void Function() action) {
    db.execute('BEGIN IMMEDIATE;');
    try {
      action();
      db.execute('COMMIT;');
    } catch (_) {
      db.execute('ROLLBACK;');
      rethrow;
    }
  }

  static String _toHex(Uint8List bytes) {
    final buf = StringBuffer();
    for (final b in bytes) {
      buf.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }
}
