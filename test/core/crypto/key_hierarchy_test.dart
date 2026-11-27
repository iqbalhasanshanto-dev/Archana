import 'package:arcana/core/crypto/aead_cipher.dart';
import 'package:arcana/core/crypto/argon2id_kdf.dart';
import 'package:arcana/core/crypto/key_hierarchy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final kdf = Argon2idKdf();
  final cipher = AeadCipher();
  final hierarchy = KeyHierarchy(kdf: kdf, cipher: cipher);

  group('KeyHierarchy & RecoveryKey', () {
    test('RecoveryKey formats into 13 hyphenated Base32 chunks and round-trips',
        () {
      final rk = hierarchy.generateRecoveryKey();
      final formatted = rk.format();
      final chunks = formatted.split('-');

      expect(chunks.length, 13);
      expect(formatted.replaceAll('-', '').length, 52);

      // Case-insensitive and whitespace-tolerant parse
      final parsed = RecoveryKey.parse(
        formatted.toLowerCase().replaceAll('-', ' '),
      );
      expect(parsed.buffer.constantTimeEquals(rk.buffer), isTrue);

      rk.wipe();
      parsed.wipe();
    });

    test('wraps VaultKey with KEK and RecoveryKey and rotates Master Password',
        () async {
      const userId = 'user-uuid-1';
      final initialSalt = kdf.generateSalt();
      final initialSecrets = await kdf.deriveAll(
        masterPassword: 'OldMasterPassword!123',
        salt: initialSalt,
        params: Argon2idParams.fastForTest,
      );
      final vaultKey = hierarchy.generateVaultKey();
      final recoveryKey = hierarchy.generateRecoveryKey();

      final bundle = hierarchy.wrapVaultKey(
        vaultKey: vaultKey,
        kek: initialSecrets.kek,
        recoveryKey: recoveryKey,
        userId: userId,
        keyVersion: 1,
      );

      // Unwrap via KEK
      final vkFromKek = hierarchy.unwrapVaultKeyWithKek(
        encryptedVaultKey: bundle.encryptedVaultKey,
        kek: initialSecrets.kek,
        userId: userId,
        keyVersion: 1,
      );
      expect(vkFromKek.constantTimeEquals(vaultKey), isTrue);

      // Unwrap via RecoveryKey
      final vkFromRecovery = hierarchy.unwrapVaultKeyWithRecoveryKey(
        recoveryEncryptedVaultKey: bundle.recoveryEncryptedVaultKey,
        recoveryKey: recoveryKey,
        userId: userId,
        keyVersion: 1,
      );
      expect(vkFromRecovery.constantTimeEquals(vaultKey), isTrue);

      // Wrong userId / keyVersion rejected
      expect(
        () => hierarchy.unwrapVaultKeyWithKek(
          encryptedVaultKey: bundle.encryptedVaultKey,
          kek: initialSecrets.kek,
          userId: 'other-user',
          keyVersion: 1,
        ),
        throwsA(isA<AeadAuthenticationException>()),
      );

      // Rotate Master Password -> re-wraps same VaultKey under new KEK
      final rotation = await hierarchy.rotateMasterPassword(
        currentVaultKey: vaultKey,
        newMasterPassword: 'NewMasterPassword!456',
        userId: userId,
        keyVersion: 1,
        params: Argon2idParams.fastForTest,
      );

      // Old KEK fails to unwrap rotated blob
      expect(
        () => hierarchy.unwrapVaultKeyWithKek(
          encryptedVaultKey: rotation.newEncryptedVaultKey,
          kek: initialSecrets.kek,
          userId: userId,
          keyVersion: 1,
        ),
        throwsA(isA<AeadAuthenticationException>()),
      );

      // New KEK unwraps exact same VaultKey
      final vkAfterRotation = hierarchy.unwrapVaultKeyWithKek(
        encryptedVaultKey: rotation.newEncryptedVaultKey,
        kek: rotation.newSecrets.kek,
        userId: userId,
        keyVersion: 1,
      );
      expect(vkAfterRotation.constantTimeEquals(vaultKey), isTrue);

      // LocalDBKey derived from VK is deterministic
      final dbKey1 = await hierarchy.deriveLocalDbKeyFromVaultKey(vaultKey);
      final dbKey2 =
          await hierarchy.deriveLocalDbKeyFromVaultKey(vkAfterRotation);
      expect(dbKey1.constantTimeEquals(dbKey2), isTrue);

      initialSecrets.wipeAll();
      rotation.newSecrets.wipeAll();
      vaultKey.wipe();
      recoveryKey.wipe();
      vkFromKek.wipe();
      vkFromRecovery.wipe();
      vkAfterRotation.wipe();
      dbKey1.wipe();
      dbKey2.wipe();
    });
  });
}
