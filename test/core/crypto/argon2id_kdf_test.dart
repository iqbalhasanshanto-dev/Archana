import 'dart:typed_data';

import 'package:arcana/core/crypto/argon2id_kdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Argon2idKdf', () {
    final kdf = Argon2idKdf();

    test('normalizes Unicode passwords with NFKC before key derivation', () async {
      final salt = Uint8List.fromList(List<int>.generate(16, (i) => i + 1));

      // NFC 'café' vs NFD 'cafe\u0301' and ligature 'ﬁ' vs 'fi'
      final secretsNfc = await kdf.deriveAll(
        masterPassword: 'caf\u00e9-\ufb01sh-pass',
        salt: salt,
        params: Argon2idParams.fastForTest,
      );
      final secretsNfd = await kdf.deriveAll(
        masterPassword: 'cafe\u0301-fish-pass',
        salt: salt,
        params: Argon2idParams.fastForTest,
      );

      expect(
        secretsNfc.masterKey.constantTimeEquals(secretsNfd.masterKey),
        isTrue,
      );
      expect(
        secretsNfc.authKey.constantTimeEquals(secretsNfd.authKey),
        isTrue,
      );
      expect(secretsNfc.kek.constantTimeEquals(secretsNfd.kek), isTrue);
      expect(
        secretsNfc.localDbKey.constantTimeEquals(secretsNfd.localDbKey),
        isTrue,
      );

      secretsNfc.wipeAll();
      secretsNfd.wipeAll();
    });

    test('HKDF domain separation yields distinct 256-bit subkeys', () async {
      final salt = Uint8List.fromList(List<int>.generate(16, (i) => 255 - i));
      final secrets = await kdf.deriveAll(
        masterPassword: 'correct-horse-battery-staple',
        salt: salt,
        params: Argon2idParams.fastForTest,
      );

      expect(secrets.masterKey.length, 32);
      expect(secrets.authKey.length, 32);
      expect(secrets.kek.length, 32);
      expect(secrets.localDbKey.length, 32);

      expect(secrets.masterKey.constantTimeEquals(secrets.authKey), isFalse);
      expect(secrets.masterKey.constantTimeEquals(secrets.kek), isFalse);
      expect(secrets.authKey.constantTimeEquals(secrets.kek), isFalse);
      expect(secrets.kek.constantTimeEquals(secrets.localDbKey), isFalse);
      expect(secrets.authKey.constantTimeEquals(secrets.localDbKey), isFalse);

      secrets.wipeAll();
      expect(secrets.masterKey.isWiped, isTrue);
      expect(secrets.authKey.isWiped, isTrue);
      expect(secrets.kek.isWiped, isTrue);
      expect(secrets.localDbKey.isWiped, isTrue);
    });

    test('production Argon2id parameters (64 MiB, t=3, p=4) derive 32-byte MK',
        () async {
      final salt = kdf.generateSalt();
      expect(salt.length, 16);

      final mk = await kdf.deriveMasterKey(
        masterPassword: 'Arcana!Production#Test2026',
        salt: salt,
        params: Argon2idParams.production,
      );
      expect(mk.length, 32);
      mk.wipe();
    });

    test('rejects empty password and undersized salt', () async {
      final shortSalt = Uint8List(4);
      expect(
        () => kdf.deriveMasterKey(
          masterPassword: '',
          salt: Uint8List(16),
          params: Argon2idParams.fastForTest,
        ),
        throwsArgumentError,
      );
      expect(
        () => kdf.deriveMasterKey(
          masterPassword: 'valid-password',
          salt: shortSalt,
          params: Argon2idParams.fastForTest,
        ),
        throwsArgumentError,
      );
      expect(() => kdf.generateSalt(8), throwsArgumentError);
    });
  });
}
