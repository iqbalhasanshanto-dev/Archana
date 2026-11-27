import 'dart:io';

import 'package:arcana/core/crypto/aead_cipher.dart';
import 'package:arcana/core/crypto/argon2id_kdf.dart';
import 'package:arcana/core/crypto/key_hierarchy.dart';
import 'package:arcana/core/storage/sqlcipher_db.dart';
import 'package:arcana/core/storage/sync_queue.dart';
import 'package:arcana/core/storage/vault_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  final kdf = Argon2idKdf();
  final cipher = AeadCipher();
  final hierarchy = KeyHierarchy(kdf: kdf, cipher: cipher);
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('arcana_db_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('VaultDatabase (SQLCipher + XChaCha20-Poly1305)', () {
    test('creates encrypted vault, persists items across lock/unlock, and tombstones deletes',
        () async {
      final dbPath = p.join(tempDir.path, 'vault.db');
      final vaultKey = hierarchy.generateVaultKey();
      final db = VaultDatabase(
        dbPath: dbPath,
        cipher: cipher,
        keyHierarchy: hierarchy,
      );

      await db.unlock(vaultKey);
      expect(db.isUnlocked, isTrue);

      final now = DateTime.now().toUtc();
      final folder = Folder(
        id: 'folder-personal',
        name: 'Personal',
        description: 'Everyday essentials',
        createdAt: now,
        updatedAt: now,
      );
      db.putFolder(folder);

      final login = LoginItem(
        id: 'item-google',
        name: 'Google — Personal',
        folderId: folder.id,
        isFavorite: true,
        username: 'adam.james@email.com',
        password: 'Correct!Horse#Battery99',
        urls: const ['https://accounts.google.com'],
        totpSecret: 'JBSWY3DPEHPK3PXP',
        notes: 'Primary Google account',
        customFields: const [
          CustomField(
            id: 'cf-1',
            name: 'Backup PIN',
            type: CustomFieldType.hidden,
            value: '998877',
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );
      final card = CardItem(
        id: 'item-visa',
        name: 'Everyday card',
        folderId: folder.id,
        cardholderName: 'Adam James',
        cardNumber: '4242424242424242',
        expiryMonth: '12',
        expiryYear: '29',
        cvv: '731',
        brand: 'Visa',
        createdAt: now,
        updatedAt: now,
      );
      final identity = IdentityItem(
        id: 'item-id',
        name: 'Personal identity',
        folderId: folder.id,
        firstName: 'Adam',
        lastName: 'James',
        documentType: 'Passport',
        documentNumber: 'GBR998877',
        createdAt: now,
        updatedAt: now,
      );
      final note = SecureNoteItem(
        id: 'item-note',
        name: 'Recovery instructions',
        folderId: folder.id,
        notes: 'Keep recovery key offline.',
        createdAt: now,
        updatedAt: now,
      );

      db.putItem(login);
      db.putItem(card);
      db.putItem(identity);
      db.putItem(note);
      db.setMetadata('user_id', 'user-1');
      db.logActivity(
        ActivityEntry(
          id: 'act-1',
          title: 'Google — Personal',
          action: 'Login created',
          itemId: login.id,
          createdAt: now,
        ),
      );

      expect(db.syncQueue.countPending(), 5);

      // Lock and verify memory access throws
      db.lock();
      expect(db.isUnlocked, isFalse);
      expect(() => db.listItems(), throwsStateError);

      // Verify raw SQLite file on disk contains ZERO plaintext secrets
      final rawDiskBytes = File(dbPath).readAsBytesSync();
      final rawDiskString = String.fromCharCodes(rawDiskBytes);
      expect(rawDiskString, isNot(contains('adam.james@email.com')));
      expect(rawDiskString, isNot(contains('Correct!Horse#Battery99')));
      expect(rawDiskString, isNot(contains('4242424242424242')));
      expect(rawDiskString, isNot(contains('JBSWY3DPEHPK3PXP')));
      expect(rawDiskString, isNot(contains('Google — Personal')));
      expect(rawDiskString, isNot(contains('Personal')));

      // Wrong VaultKey must fail to open SQLCipher database
      final wrongKey = hierarchy.generateVaultKey();
      final wrongDb = VaultDatabase(
        dbPath: dbPath,
        cipher: cipher,
        keyHierarchy: hierarchy,
      );
      await expectLater(wrongDb.unlock(wrongKey), throwsException);
      wrongKey.wipe();

      // Re-unlock with original VaultKey and verify full fidelity
      await db.unlock(vaultKey);
      expect(db.getMetadata('user_id'), 'user-1');

      final loadedFolder = db.getFolder(folder.id);
      expect(loadedFolder, isNotNull);
      expect(loadedFolder!.name, 'Personal');

      final loadedLogin = db.getItem(login.id) as LoginItem?;
      expect(loadedLogin, isNotNull);
      expect(loadedLogin!.username, 'adam.james@email.com');
      expect(loadedLogin.password, 'Correct!Horse#Battery99');
      expect(loadedLogin.totpSecret, 'JBSWY3DPEHPK3PXP');
      expect(loadedLogin.customFields.single.value, '998877');

      expect(db.listItems().length, 4);
      expect(db.listItems(type: VaultItemType.card).length, 1);

      final activities = db.listActivities();
      expect(activities.length, 1);
      expect(activities.first.action, 'Login created');

      // Delete item -> creates tombstone and coalesces outbox entry to delete
      db.deleteItem(card.id);
      expect(db.getItem(card.id), isNull);
      expect(db.getItem(card.id, includeDeleted: true)?.isDeleted, isTrue);
      expect(db.listItems().length, 3);
      expect(db.listItems(includeDeleted: true).length, 4);

      final pending = db.syncQueue.pendingMutations();
      expect(pending.length, 5);
      final cardMutation = pending.firstWhere((e) => e.entityId == card.id);
      expect(cardMutation.operation, SyncOperation.delete);

      db.syncQueue.markFailed(cardMutation.id, 'offline');
      expect(
        db.syncQueue
            .pendingMutations()
            .firstWhere((e) => e.id == cardMutation.id)
            .attempts,
        1,
      );

      db.syncQueue.markSynced(cardMutation.id);
      expect(db.syncQueue.countPending(), 4);

      db.lock();
      vaultKey.wipe();
    });
  });
}
