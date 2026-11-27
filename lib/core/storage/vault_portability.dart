import 'dart:convert';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../crypto/aead_cipher.dart';
import '../crypto/argon2id_kdf.dart';
import '../storage/sqlcipher_db.dart';
import '../storage/vault_models.dart';

/// Supported plaintext third-party export sources for local-only import.
enum VaultImportFormat {
  chrome('Chrome CSV'),
  bitwardenCsv('Bitwarden CSV'),
  bitwardenJson('Bitwarden JSON'),
  onePasswordCsv('1Password CSV');

  const VaultImportFormat(this.label);
  final String label;
}

/// Summary returned after an encrypted `.arcana` import or CSV/JSON import.
final class VaultImportResult {
  const VaultImportResult({
    required this.importedItems,
    required this.importedFolders,
    this.skippedRows = 0,
  });

  final int importedItems;
  final int importedFolders;
  final int skippedRows;
}

/// Encrypted `.arcana` backup exporter/importer (Argon2id + XChaCha20-Poly1305)
/// plus memory-only local importers for Chrome, Bitwarden, and 1Password.
final class VaultPortability {
  VaultPortability({
    Argon2idKdf? kdf,
    AeadCipher? cipher,
    Uuid? uuid,
    this.kdfParams = Argon2idParams.production,
  })  : _kdf = kdf ?? Argon2idKdf(),
        _cipher = cipher ?? AeadCipher(),
        _uuid = uuid ?? const Uuid();

  static const String archiveMagic = 'ARCANA_ENC_V1';
  static const int archiveVersion = 1;
  static const String _backupSubkeyInfo = 'arcana-backup-v1';

  final Argon2idKdf _kdf;
  final AeadCipher _cipher;
  final Uuid _uuid;
  final Argon2idParams kdfParams;

  /// Exports all active folders and items into a passphrase-protected
  /// `.arcana` JSON envelope (`Argon2id` + `XChaCha20-Poly1305`).
  Future<String> exportEncryptedArchive({
    required VaultDatabase db,
    required String passphrase,
  }) async {
    if (passphrase.isEmpty) {
      throw ArgumentError('Export passphrase cannot be empty.');
    }

    final salt = _kdf.generateSalt(kdfParams.saltLength);
    final saltB64 = base64Encode(salt);
    final mk = await _kdf.deriveMasterKey(
      masterPassword: passphrase,
      salt: salt,
      params: kdfParams,
    );
    final backupKey = await _kdf.deriveSubkey(
      rootKey: mk,
      info: _backupSubkeyInfo,
    );
    mk.wipe();

    try {
      final folders = db.listFolders();
      final items = db.listItems();
      final payload = <String, dynamic>{
        'exportedAt': DateTime.now().toUtc().millisecondsSinceEpoch,
        'folders': folders.map((f) => f.toJson()).toList(),
        'items': items.map((i) => i.toJson()).toList(),
        'version': archiveVersion,
      };
      final plainBytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
      try {
        final aad = _buildBackupAad(saltB64, archiveVersion);
        final encrypted = _cipher.encrypt(
          plaintext: plainBytes,
          key: backupKey,
          aad: aad,
        );
        return const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
          'ciphertext': base64Encode(encrypted.ciphertext),
          'kdfParams': kdfParams.toJson(),
          'kdfSalt': saltB64,
          'magic': archiveMagic,
          'nonce': base64Encode(encrypted.nonce),
          'version': archiveVersion,
        });
      } finally {
        plainBytes.fillRange(0, plainBytes.length, 0);
      }
    } finally {
      backupKey.wipe();
    }
  }

  /// Decrypts an `.arcana` archive using [passphrase], validates AEAD integrity,
  /// and writes imported folders/items into [db] (queued for sync).
  Future<VaultImportResult> importEncryptedArchive({
    required VaultDatabase db,
    required String archiveJsonText,
    required String passphrase,
  }) async {
    final envelope = jsonDecode(archiveJsonText) as Map<String, dynamic>;
    if (envelope['magic'] != archiveMagic) {
      throw const FormatException('Not a valid .arcana encrypted archive.');
    }

    final version = (envelope['version'] as num?)?.toInt() ?? 1;
    final saltB64 = envelope['kdfSalt'] as String;
    final salt = base64Decode(saltB64);
    final params =
        Argon2idParams.fromJson(envelope['kdfParams'] as Map<String, dynamic>);

    final mk = await _kdf.deriveMasterKey(
      masterPassword: passphrase,
      salt: salt,
      params: params,
    );
    final backupKey = await _kdf.deriveSubkey(
      rootKey: mk,
      info: _backupSubkeyInfo,
    );
    mk.wipe();

    try {
      final payload = EncryptedPayload.fromBase64Json(envelope);
      final plainBytes = _cipher.decrypt(
        payload: payload,
        key: backupKey,
        aad: _buildBackupAad(saltB64, version),
      );
      try {
        final decoded =
            jsonDecode(utf8.decode(plainBytes)) as Map<String, dynamic>;
        final rawFolders =
            (decoded['folders'] as List<dynamic>? ?? const <dynamic>[])
                .cast<Map<String, dynamic>>();
        final rawItems =
            (decoded['items'] as List<dynamic>? ?? const <dynamic>[])
                .cast<Map<String, dynamic>>();

        final folderIdMap = <String, String>{};
        final existingByName = <String, Folder>{
          for (final f in db.listFolders()) f.name.toLowerCase(): f,
        };

        var foldersAdded = 0;
        for (final rf in rawFolders) {
          final parsed = Folder.fromJson(rf);
          final existing = existingByName[parsed.name.toLowerCase()];
          if (existing != null) {
            folderIdMap[parsed.id] = existing.id;
            continue;
          }
          final newId = _uuid.v4();
          folderIdMap[parsed.id] = newId;
          final now = DateTime.now().toUtc();
          db.putFolder(
            Folder(
              id: newId,
              name: parsed.name,
              description: parsed.description,
              colorHex: parsed.colorHex,
              createdAt: now,
              updatedAt: now,
            ),
            enqueueSync: true,
          );
          foldersAdded++;
        }

        var itemsAdded = 0;
        for (final ri in rawItems) {
          final map = Map<String, dynamic>.from(ri);
          map['id'] = _uuid.v4();
          map['syncVersion'] = 0;
          map['isDeleted'] = false;
          final oldFolderId = map['folderId'] as String?;
          if (oldFolderId != null && folderIdMap.containsKey(oldFolderId)) {
            map['folderId'] = folderIdMap[oldFolderId];
          }
          db.putItem(VaultItem.fromJson(map), enqueueSync: true);
          itemsAdded++;
        }

        return VaultImportResult(
          importedItems: itemsAdded,
          importedFolders: foldersAdded,
        );
      } finally {
        plainBytes.fillRange(0, plainBytes.length, 0);
      }
    } finally {
      backupKey.wipe();
    }
  }

  /// Imports Chrome, Bitwarden CSV/JSON, or 1Password CSV strictly in memory,
  /// encrypting every record into SQLCipher [db] and queueing sync mutations.
  VaultImportResult importThirdParty({
    required VaultDatabase db,
    required VaultImportFormat format,
    required String rawContent,
  }) {
    return switch (format) {
      VaultImportFormat.chrome => _importChromeCsv(db, rawContent),
      VaultImportFormat.bitwardenCsv => _importBitwardenCsv(db, rawContent),
      VaultImportFormat.bitwardenJson => _importBitwardenJson(db, rawContent),
      VaultImportFormat.onePasswordCsv => _importOnePasswordCsv(db, rawContent),
    };
  }

  VaultImportResult _importChromeCsv(VaultDatabase db, String csvText) {
    final table = parseCsv(csvText);
    if (table.length < 2) {
      return const VaultImportResult(importedItems: 0, importedFolders: 0);
    }

    final header = _headerIndex(table.first);
    var imported = 0;
    var skipped = 0;
    final now = DateTime.now().toUtc();

    for (var r = 1; r < table.length; r++) {
      final row = table[r];
      final url = _cell(row, header, const ['url', 'origin']);
      final name = _cell(row, header, const ['name', 'title']) ??
          _hostLabel(url) ??
          'Imported Login';
      final username = _cell(row, header, const ['username', 'user']) ?? '';
      final password = _cell(row, header, const ['password']) ?? '';
      final note = _cell(row, header, const ['note', 'notes']);

      if (username.isEmpty && password.isEmpty && (url?.isEmpty ?? true)) {
        skipped++;
        continue;
      }

      db.putItem(
        LoginItem(
          id: _uuid.v4(),
          name: name,
          createdAt: now,
          updatedAt: now,
          username: username,
          password: password,
          urls: url != null && url.isNotEmpty ? <String>[url] : const <String>[],
          notes: note != null && note.isNotEmpty ? note : null,
        ),
        enqueueSync: true,
      );
      imported++;
    }
    return VaultImportResult(
      importedItems: imported,
      importedFolders: 0,
      skippedRows: skipped,
    );
  }

  VaultImportResult _importBitwardenCsv(VaultDatabase db, String csvText) {
    final table = parseCsv(csvText);
    if (table.length < 2) {
      return const VaultImportResult(importedItems: 0, importedFolders: 0);
    }

    final header = _headerIndex(table.first);
    final foldersByName = <String, String>{
      for (final f in db.listFolders()) f.name.toLowerCase(): f.id,
    };

    var foldersAdded = 0;
    var itemsAdded = 0;
    var skipped = 0;
    final now = DateTime.now().toUtc();

    String? ensureFolder(String? folderName) {
      final trimmed = folderName?.trim() ?? '';
      if (trimmed.isEmpty) return null;
      final existingId = foldersByName[trimmed.toLowerCase()];
      if (existingId != null) return existingId;
      final newId = _uuid.v4();
      db.putFolder(
        Folder(
          id: newId,
          name: trimmed,
          createdAt: now,
          updatedAt: now,
        ),
        enqueueSync: true,
      );
      foldersByName[trimmed.toLowerCase()] = newId;
      foldersAdded++;
      return newId;
    }

    for (var r = 1; r < table.length; r++) {
      final row = table[r];
      final type = (_cell(row, header, const ['type']) ?? 'login').toLowerCase();
      final name = _cell(row, header, const ['name']) ?? 'Imported Item';
      final folderId = ensureFolder(_cell(row, header, const ['folder']));
      final favorite = _cell(row, header, const ['favorite']) == '1' ||
          _cell(row, header, const ['favorite'])?.toLowerCase() == 'true';
      final notes = _cell(row, header, const ['notes']);

      if (type == 'note') {
        db.putItem(
          SecureNoteItem(
            id: _uuid.v4(),
            name: name,
            folderId: folderId,
            isFavorite: favorite,
            notes: notes ?? '',
            createdAt: now,
            updatedAt: now,
          ),
          enqueueSync: true,
        );
        itemsAdded++;
        continue;
      }

      if (type != 'login') {
        skipped++;
        continue;
      }

      final uri = _cell(row, header, const ['login_uri']);
      final username = _cell(row, header, const ['login_username']) ?? '';
      final password = _cell(row, header, const ['login_password']) ?? '';
      final totp = _cell(row, header, const ['login_totp']);

      db.putItem(
        LoginItem(
          id: _uuid.v4(),
          name: name,
          folderId: folderId,
          isFavorite: favorite,
          notes: notes != null && notes.isNotEmpty ? notes : null,
          createdAt: now,
          updatedAt: now,
          username: username,
          password: password,
          urls: uri != null && uri.isNotEmpty ? <String>[uri] : const <String>[],
          totpSecret: totp != null && totp.isNotEmpty ? totp : null,
        ),
        enqueueSync: true,
      );
      itemsAdded++;
    }

    return VaultImportResult(
      importedItems: itemsAdded,
      importedFolders: foldersAdded,
      skippedRows: skipped,
    );
  }

  VaultImportResult _importBitwardenJson(VaultDatabase db, String jsonText) {
    final root = jsonDecode(jsonText) as Map<String, dynamic>;
    final rawFolders =
        (root['folders'] as List<dynamic>? ?? const <dynamic>[])
            .cast<Map<String, dynamic>>();
    final rawItems = (root['items'] as List<dynamic>? ?? const <dynamic>[])
        .cast<Map<String, dynamic>>();

    final existingByName = <String, String>{
      for (final f in db.listFolders()) f.name.toLowerCase(): f.id,
    };
    final folderMap = <String, String>{};
    final now = DateTime.now().toUtc();
    var foldersAdded = 0;

    for (final rf in rawFolders) {
      final oldId = rf['id'] as String?;
      final name = (rf['name'] as String?)?.trim() ?? '';
      if (oldId == null || name.isEmpty) continue;
      final existing = existingByName[name.toLowerCase()];
      if (existing != null) {
        folderMap[oldId] = existing;
      } else {
        final newId = _uuid.v4();
        db.putFolder(
          Folder(id: newId, name: name, createdAt: now, updatedAt: now),
          enqueueSync: true,
        );
        folderMap[oldId] = newId;
        existingByName[name.toLowerCase()] = newId;
        foldersAdded++;
      }
    }

    var itemsAdded = 0;
    var skipped = 0;
    for (final ri in rawItems) {
      final type = (ri['type'] as num?)?.toInt() ?? 1;
      final name = (ri['name'] as String?)?.trim() ?? 'Imported Item';
      final folderId = folderMap[ri['folderId'] as String?];
      final favorite = ri['favorite'] as bool? ?? false;
      final notes = ri['notes'] as String?;

      if (type == 1) {
        final login = ri['login'] as Map<String, dynamic>? ?? const {};
        final uris = (login['uris'] as List<dynamic>? ?? const <dynamic>[])
            .map((e) => (e as Map<String, dynamic>)['uri'] as String?)
            .whereType<String>()
            .where((u) => u.isNotEmpty)
            .toList();
        db.putItem(
          LoginItem(
            id: _uuid.v4(),
            name: name,
            folderId: folderId,
            isFavorite: favorite,
            notes: notes,
            createdAt: now,
            updatedAt: now,
            username: (login['username'] as String?) ?? '',
            password: (login['password'] as String?) ?? '',
            urls: uris,
            totpSecret: login['totp'] as String?,
          ),
          enqueueSync: true,
        );
        itemsAdded++;
      } else if (type == 2) {
        db.putItem(
          SecureNoteItem(
            id: _uuid.v4(),
            name: name,
            folderId: folderId,
            isFavorite: favorite,
            notes: notes ?? '',
            createdAt: now,
            updatedAt: now,
          ),
          enqueueSync: true,
        );
        itemsAdded++;
      } else if (type == 3) {
        final card = ri['card'] as Map<String, dynamic>? ?? const {};
        db.putItem(
          CardItem(
            id: _uuid.v4(),
            name: name,
            folderId: folderId,
            isFavorite: favorite,
            notes: notes,
            createdAt: now,
            updatedAt: now,
            cardholderName: (card['cardholderName'] as String?) ?? '',
            cardNumber: (card['number'] as String?) ?? '',
            expiryMonth: (card['expMonth'] as String?) ?? '',
            expiryYear: (card['expYear'] as String?) ?? '',
            cvv: card['code'] as String?,
            brand: card['brand'] as String?,
          ),
          enqueueSync: true,
        );
        itemsAdded++;
      } else {
        skipped++;
      }
    }

    return VaultImportResult(
      importedItems: itemsAdded,
      importedFolders: foldersAdded,
      skippedRows: skipped,
    );
  }

  VaultImportResult _importOnePasswordCsv(VaultDatabase db, String csvText) {
    final table = parseCsv(csvText);
    if (table.length < 2) {
      return const VaultImportResult(importedItems: 0, importedFolders: 0);
    }

    final header = _headerIndex(table.first);
    var itemsAdded = 0;
    var skipped = 0;
    final now = DateTime.now().toUtc();

    for (var r = 1; r < table.length; r++) {
      final row = table[r];
      final type = (_cell(row, header, const ['type']) ?? 'login').toLowerCase();
      final name =
          _cell(row, header, const ['title', 'name']) ?? 'Imported Item';
      final notes = _cell(row, header, const ['notes']);

      if (type.contains('note')) {
        db.putItem(
          SecureNoteItem(
            id: _uuid.v4(),
            name: name,
            notes: notes ?? '',
            createdAt: now,
            updatedAt: now,
          ),
          enqueueSync: true,
        );
        itemsAdded++;
        continue;
      }

      final url = _cell(row, header, const ['url', 'website']);
      final username = _cell(row, header, const ['username']) ?? '';
      final password = _cell(row, header, const ['password']) ?? '';
      final otp = _cell(row, header, const ['otpauth', 'totp', 'one-time password']);

      if (username.isEmpty && password.isEmpty && (url?.isEmpty ?? true)) {
        skipped++;
        continue;
      }

      db.putItem(
        LoginItem(
          id: _uuid.v4(),
          name: name,
          notes: notes != null && notes.isNotEmpty ? notes : null,
          createdAt: now,
          updatedAt: now,
          username: username,
          password: password,
          urls: url != null && url.isNotEmpty ? <String>[url] : const <String>[],
          totpSecret: otp != null && otp.isNotEmpty ? otp : null,
        ),
        enqueueSync: true,
      );
      itemsAdded++;
    }

    return VaultImportResult(
      importedItems: itemsAdded,
      importedFolders: 0,
      skippedRows: skipped,
    );
  }

  /// Minimal RFC 4180 CSV parser handling quoted commas, newlines, and `""`.
  static List<List<String>> parseCsv(String input) {
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          cell.write(ch);
        }
        continue;
      }

      if (ch == '"') {
        inQuotes = true;
      } else if (ch == ',') {
        row.add(cell.toString());
        cell.clear();
      } else if (ch == '\r') {
        if (i + 1 < input.length && input[i + 1] == '\n') {
          i++;
        }
        row.add(cell.toString());
        cell.clear();
        if (row.any((c) => c.isNotEmpty)) {
          rows.add(row);
        }
        row = <String>[];
      } else if (ch == '\n') {
        row.add(cell.toString());
        cell.clear();
        if (row.any((c) => c.isNotEmpty)) {
          rows.add(row);
        }
        row = <String>[];
      } else {
        cell.write(ch);
      }
    }

    if (cell.isNotEmpty || row.isNotEmpty) {
      row.add(cell.toString());
      if (row.any((c) => c.isNotEmpty)) {
        rows.add(row);
      }
    }
    return rows;
  }

  static Map<String, int> _headerIndex(List<String> headerRow) {
    final map = <String, int>{};
    for (var i = 0; i < headerRow.length; i++) {
      map[headerRow[i].trim().toLowerCase()] = i;
    }
    return map;
  }

  static String? _cell(
    List<String> row,
    Map<String, int> header,
    List<String> keys,
  ) {
    for (final k in keys) {
      final idx = header[k];
      if (idx != null && idx < row.length) {
        return row[idx].trim();
      }
    }
    return null;
  }

  static String? _hostLabel(String? rawUrl) {
    if (rawUrl == null || rawUrl.isEmpty) return null;
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.host.isEmpty) return null;
    return uri.host;
  }

  static Uint8List _buildBackupAad(String saltB64, int version) =>
      Uint8List.fromList(utf8.encode('arcana-backup-v$version|$saltB64'));
}
