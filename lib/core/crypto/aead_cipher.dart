import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

import 'secure_buffer.dart';

/// Thrown when AEAD decryption fails authentication (wrong key, tampered
/// ciphertext/nonce/tag, or mismatched AAD).
final class AeadAuthenticationException implements Exception {
  const AeadAuthenticationException([
    this.message = 'AEAD authentication failed.',
  ]);

  final String message;

  @override
  String toString() => 'AeadAuthenticationException: $message';
}

/// Authenticated encrypted payload (`ciphertext || 16-byte Poly1305 tag` +
/// 24-byte nonce).
final class EncryptedPayload {
  const EncryptedPayload({
    required this.ciphertext,
    required this.nonce,
  });

  factory EncryptedPayload.fromBase64Json(Map<String, dynamic> json) {
    return EncryptedPayload(
      ciphertext: base64Decode(json['ciphertext'] as String),
      nonce: base64Decode(json['nonce'] as String),
    );
  }

  final Uint8List ciphertext;
  final Uint8List nonce;

  Map<String, dynamic> toBase64Json() => <String, dynamic>{
        'ciphertext': base64Encode(ciphertext),
        'nonce': base64Encode(nonce),
      };
}

/// XChaCha20-Poly1305 AEAD cipher (RFC/draft-irtf-cfrg-xchacha) using 24-byte
/// CSPRNG nonces and 16-byte Poly1305 authentication tags.
final class AeadCipher {
  AeadCipher({Random? secureRandom})
      : _random = secureRandom ?? Random.secure(),
        _cipher = DartXchacha20.poly1305Aead(
          random: secureRandom ?? Random.secure(),
        );

  static const int keyBytes = 32;
  static const int nonceBytes = 24;
  static const int macBytes = 16;

  final Random _random;
  final DartXchacha20 _cipher;

  /// Generates [length] cryptographically secure random bytes.
  Uint8List randomBytes(int length) =>
      Uint8List.fromList(List<int>.generate(length, (_) => _random.nextInt(256)));

  /// Builds canonical AAD binding a vault record's structural identity so
  /// ciphertexts cannot be transplanted across items, types, or versions.
  static Uint8List buildRecordAad({
    required String itemUuid,
    required String itemType,
    required int schemaVersion,
    required int syncVersion,
  }) {
    if (itemUuid.isEmpty || itemType.isEmpty) {
      throw ArgumentError('itemUuid and itemType must be non-empty for AAD.');
    }
    return Uint8List.fromList(
      utf8.encode('$itemUuid|$itemType|$schemaVersion|$syncVersion'),
    );
  }

  /// Builds canonical AAD for key-wrapping payloads.
  static Uint8List buildKeyWrapAad({
    required String userId,
    required int keyVersion,
    required String purpose,
  }) {
    if (userId.isEmpty || purpose.isEmpty) {
      throw ArgumentError('userId and purpose must be non-empty for AAD.');
    }
    return Uint8List.fromList(utf8.encode('$userId|$keyVersion|$purpose'));
  }

  /// Encrypts [plaintext] with [key] using a fresh 24-byte CSPRNG nonce and
  /// binds [aad] into the Poly1305 authentication tag.
  EncryptedPayload encrypt({
    required Uint8List plaintext,
    required SecureBuffer key,
    required Uint8List aad,
    Uint8List? nonceOverride,
  }) {
    if (key.length != keyBytes) {
      throw ArgumentError.value(
        key.length,
        'key',
        'XChaCha20-Poly1305 requires a 32-byte key.',
      );
    }
    if (aad.isEmpty) {
      throw ArgumentError('AAD must not be empty.');
    }

    final nonce = nonceOverride != null
        ? Uint8List.fromList(nonceOverride)
        : randomBytes(nonceBytes);
    if (nonce.length != nonceBytes) {
      throw ArgumentError.value(
        nonce.length,
        'nonce',
        'XChaCha20-Poly1305 requires a 24-byte nonce.',
      );
    }

    final keyBytesCopy = key.copyBytes();
    try {
      final secretBox = _cipher.encryptSync(
        plaintext,
        secretKey: SecretKeyData(keyBytesCopy),
        nonce: nonce,
        aad: aad,
      );
      return EncryptedPayload(
        ciphertext: secretBox.concatenation(nonce: false, mac: true),
        nonce: nonce,
      );
    } finally {
      keyBytesCopy.fillRange(0, keyBytesCopy.length, 0);
    }
  }

  /// Decrypts [payload] with [key] and verifies [aad].
  ///
  /// Throws [AeadAuthenticationException] on authentication failure.
  Uint8List decrypt({
    required EncryptedPayload payload,
    required SecureBuffer key,
    required Uint8List aad,
  }) {
    if (key.length != keyBytes) {
      throw ArgumentError.value(
        key.length,
        'key',
        'XChaCha20-Poly1305 requires a 32-byte key.',
      );
    }
    if (payload.nonce.length != nonceBytes) {
      throw const AeadAuthenticationException('Invalid nonce length.');
    }
    if (payload.ciphertext.length < macBytes) {
      throw const AeadAuthenticationException('Ciphertext shorter than MAC.');
    }
    if (aad.isEmpty) {
      throw ArgumentError('AAD must not be empty.');
    }

    final splitIndex = payload.ciphertext.length - macBytes;
    final body = Uint8List.sublistView(payload.ciphertext, 0, splitIndex);
    final mac = Uint8List.sublistView(payload.ciphertext, splitIndex);
    final box = SecretBox(
      body,
      nonce: payload.nonce,
      mac: Mac(mac),
    );

    final keyBytesCopy = key.copyBytes();
    try {
      final clear = _cipher.decryptSync(
        box,
        secretKey: SecretKeyData(keyBytesCopy),
        aad: aad,
      );
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const AeadAuthenticationException();
    } finally {
      keyBytesCopy.fillRange(0, keyBytesCopy.length, 0);
    }
  }
}
