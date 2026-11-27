import 'dart:convert';
import 'dart:typed_data';

import 'package:arcana/core/crypto/aead_cipher.dart';
import 'package:arcana/core/crypto/secure_buffer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cipher = AeadCipher();

  group('AeadCipher (XChaCha20-Poly1305)', () {
    test('encrypts and decrypts with unique 24-byte nonces and strict AAD', () {
      final key = SecureBuffer.adopt(cipher.randomBytes(32));
      final aad = AeadCipher.buildRecordAad(
        itemUuid: 'item-123',
        itemType: 'login',
        schemaVersion: 1,
        syncVersion: 1,
      );
      final plaintext = Uint8List.fromList(utf8.encode('super-secret-value'));

      final enc1 = cipher.encrypt(plaintext: plaintext, key: key, aad: aad);
      final enc2 = cipher.encrypt(plaintext: plaintext, key: key, aad: aad);

      expect(enc1.nonce.length, 24);
      expect(enc2.nonce.length, 24);
      expect(enc1.nonce, isNot(equals(enc2.nonce)));
      expect(enc1.ciphertext, isNot(equals(plaintext)));

      final dec = cipher.decrypt(payload: enc1, key: key, aad: aad);
      expect(utf8.decode(dec), 'super-secret-value');

      key.wipe();
    });

    test('fails authentication on tampered ciphertext, wrong key, or AAD mismatch',
        () {
      final key = SecureBuffer.adopt(cipher.randomBytes(32));
      final wrongKey = SecureBuffer.adopt(cipher.randomBytes(32));
      final aad = AeadCipher.buildRecordAad(
        itemUuid: 'item-123',
        itemType: 'login',
        schemaVersion: 1,
        syncVersion: 1,
      );
      final plaintext = Uint8List.fromList(utf8.encode('secret'));
      final payload = cipher.encrypt(plaintext: plaintext, key: key, aad: aad);

      // Tamper ciphertext byte
      final tamperedBytes = Uint8List.fromList(payload.ciphertext);
      tamperedBytes[0] ^= 0xFF;
      expect(
        () => cipher.decrypt(
          payload: EncryptedPayload(
            ciphertext: tamperedBytes,
            nonce: payload.nonce,
          ),
          key: key,
          aad: aad,
        ),
        throwsA(isA<AeadAuthenticationException>()),
      );

      // Wrong key
      expect(
        () => cipher.decrypt(payload: payload, key: wrongKey, aad: aad),
        throwsA(isA<AeadAuthenticationException>()),
      );

      // Mismatched AAD (e.g., item transplant or syncVersion rollback)
      final wrongUuidAad = AeadCipher.buildRecordAad(
        itemUuid: 'item-999',
        itemType: 'login',
        schemaVersion: 1,
        syncVersion: 1,
      );
      final wrongVersionAad = AeadCipher.buildRecordAad(
        itemUuid: 'item-123',
        itemType: 'login',
        schemaVersion: 1,
        syncVersion: 2,
      );
      expect(
        () => cipher.decrypt(payload: payload, key: key, aad: wrongUuidAad),
        throwsA(isA<AeadAuthenticationException>()),
      );
      expect(
        () => cipher.decrypt(payload: payload, key: key, aad: wrongVersionAad),
        throwsA(isA<AeadAuthenticationException>()),
      );

      key.wipe();
      wrongKey.wipe();
    });
  });
}
