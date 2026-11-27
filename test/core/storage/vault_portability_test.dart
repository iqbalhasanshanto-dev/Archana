import 'dart:io';

import 'package:arcana/core/crypto/aead_cipher.dart';
import 'package:arcana/core/crypto/argon2id_kdf.dart';
import 'package:arcana/core/crypto/key_hierarchy.dart';
import 'package:arcana/core/storage/sqlcipher_db.dart';
import 'package:arcana/core/storage/vault_models.dart';
import 'package:arcana/core/storage/vault_portability.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  final kdf = Argon2idKdf();
  final cipher = AeadCipher();
  final hierarchy = KeyHierarchy(kdf: kdf, cipher: cipher);
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('arcana_portability_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<VaultDatabase> openTempDb(String filename) async {
    final db = VaultDatabase(
      dbPath: p.join(tempDir.path, filename),
      cipher: cipher,
      keyHierarchy: hierarchy,
    );
    await db.unlock(hierarchy.generateVaultKey());
    return db;
  }

  group('VaultPortability encrypted .arcana & third-party importers', () {
    test('exports and restores encrypted .arcana archive across vaults', () async {
      final sourceDb = await openTempDb('source.db');
      final destDb = await openTempDb('dest.db');
      final portability = VaultPortability(kdfParams: Argon2idParams.fastForTest);
      final now = DateTime.now().toUtc();

      final workFolder = Folder(
        id: 'folder-work',
        name: 'Work',
        description: 'Engineering accounts',
        createdAt: now,
        updatedAt: now,
      );
      sourceDb.putFolder(workFolder);
      sourceDb.putItem(
        LoginItem(
          id: 'login-gh',
          name: 'GitHub Work',
          folderId: workFolder.id,
          createdAt: now,
          updatedAt: now,
          username: 'adam.james@work.dev',
          password: 'UltraSecret!BackupPassword99',
          urls: const ['https://github.com'],
          totpSecret: 'JBSWY3DPEHPK3PXP',
        ),
      );
      sourceDb.putItem(
        SecureNoteItem(
          id: 'note-recovery',
          name: 'SSH Key Fingerprint',
          createdAt: now,
          updatedAt: now,
          notes: 'SHA256:arcana-test-recovery-note',
        ),
      );

      final archive = await portability.exportEncryptedArchive(
        db: sourceDb,
        passphrase: 'backup-passphrase-2026',
      );
      expect(archive, contains('ARCANA_ENC_V1'));
      expect(archive, isNot(contains('UltraSecret!BackupPassword99')));
      expect(archive, isNot(contains('JBSWY3DPEHPK3PXP')));

      // Wrong passphrase fails.
      await expectLater(
        () => portability.importEncryptedArchive(
          db: destDb,
          archiveJsonText: archive,
          passphrase: 'wrong-passphrase',
        ),
        throwsA(anything),
      );

      // Correct passphrase restores into destDb and queues sync.
      final res = await portability.importEncryptedArchive(
        db: destDb,
        archiveJsonText: archive,
        passphrase: 'backup-passphrase-2026',
      );
      expect(res.importedFolders, 1);
      expect(res.importedItems, 2);

      final items = destDb.listItems();
      expect(items.length, 2);
      final restoredLogin = items.whereType<LoginItem>().single;
      expect(restoredLogin.password, 'UltraSecret!BackupPassword99');
      expect(restoredLogin.totpSecret, 'JBSWY3DPEHPK3PXP');
      expect(destDb.syncQueue.countPending(), greaterThanOrEqualTo(2));

      sourceDb.lock();
      destDb.lock();
    });

    test('imports Chrome CSV, Bitwarden CSV/JSON, and 1Password CSV in memory',
        () async {
      final db = await openTempDb('imports.db');
      final portability = VaultPortability(kdfParams: Argon2idParams.fastForTest);

      const chromeCsv =
          'name,url,username,password,note\n'
          'Google,https://accounts.google.com,adam@gmail.com,ChromePass!123,"Personal, primary"\n'
          'EmptyRow,,,,ignored\n';
      final chromeRes = portability.importThirdParty(
        db: db,
        format: VaultImportFormat.chrome,
        rawContent: chromeCsv,
      );
      expect(chromeRes.importedItems, 1);
      expect(chromeRes.skippedRows, 1);

      const bitwardenJson = '''
      {
        "folders": [{"id": "bw-f1", "name": "Finance"}],
        "items": [
          {
            "id": "bw-1",
            "type": 1,
            "folderId": "bw-f1",
            "name": "Mercury Bank",
            "login": {
              "username": "finance@arcana.dev",
              "password": "Bitwarden!StrongPassword",
              "totp": "JBSWY3DPEHPK3PXP",
              "uris": [{"uri": "https://mercury.com"}]
            }
          }
        ]
      }
      ''';
      final bwJsonRes = portability.importThirdParty(
        db: db,
        format: VaultImportFormat.bitwardenJson,
        rawContent: bitwardenJson,
      );
      expect(bwJsonRes.importedFolders, 1);
      expect(bwJsonRes.importedItems, 1);

      const bitwardenCsv =
          'folder,favorite,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp\n'
          'Social,0,login,Mastodon,,,0,https://mastodon.social,@adam,MastodonPass!99,GEZDGNBVGY3TQOJQ\n';
      final bwCsvRes = portability.importThirdParty(
        db: db,
        format: VaultImportFormat.bitwardenCsv,
        rawContent: bitwardenCsv,
      );
      expect(bwCsvRes.importedItems, 1);

      const onePasswordCsv =
          'Title,Url,Username,Password,Notes\n'
          'Figma,https://figma.com,adam@design.io,FigmaPass!88,Design workspace\n';
      final opRes = portability.importThirdParty(
        db: db,
        format: VaultImportFormat.onePasswordCsv,
        rawContent: onePasswordCsv,
      );
      expect(opRes.importedItems, 1);

      final logins = db.listItems().whereType<LoginItem>().toList();
      expect(logins.length, 4);
      expect(
        logins.firstWhere((l) => l.name == 'Mercury Bank').totpSecret,
        'JBSWY3DPEHPK3PXP',
      );
      expect(db.syncQueue.countPending(), greaterThanOrEqualTo(4));
      db.lock();
    });
  });
}
