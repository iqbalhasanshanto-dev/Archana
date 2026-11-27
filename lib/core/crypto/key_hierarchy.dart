import 'dart:math';
import 'dart:typed_data';

import 'aead_cipher.dart';
import 'argon2id_kdf.dart';
import 'secure_buffer.dart';

/// 256-bit Recovery Key formatted as hyphenated 4-character RFC 4648 Base32
/// chunks (52 characters = 13 groups of 4, exact 256-bit encoding).
final class RecoveryKey {
  RecoveryKey._(this._buffer);

  /// Generates a fresh 256-bit Recovery Key from [Random.secure].
  factory RecoveryKey.generate([Random? secureRandom]) {
    final rng = secureRandom ?? Random.secure();
    final bytes = Uint8List.fromList(
      List<int>.generate(32, (_) => rng.nextInt(256)),
    );
    return RecoveryKey._(SecureBuffer.adopt(bytes));
  }

  /// Parses a user-entered formatted Recovery Key string (ignores hyphens and
  /// whitespace, case-insensitive).
  factory RecoveryKey.parse(String formatted) {
    final cleaned =
        formatted.replaceAll(RegExp(r'[\s\-]'), '').toUpperCase();
    if (cleaned.length != 52) {
      throw FormatException(
        'Recovery key must decode to 256 bits (52 Base32 characters), got ${cleaned.length}.',
      );
    }
    final bytes = _base32Decode(cleaned);
    if (bytes.length != 32) {
      throw FormatException('Expected 32 bytes, got ${bytes.length}.');
    }
    return RecoveryKey._(SecureBuffer.adopt(bytes));
  }

  static const String _alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  final SecureBuffer _buffer;

  /// Direct access to the underlying 32-byte key buffer.
  SecureBuffer get buffer => _buffer;

  /// Formats the 256-bit key into 13 hyphen-separated 4-character Base32 groups.
  String format() {
    return _buffer.runUnlocked((bytes) {
      final raw = _base32Encode(bytes);
      final groups = <String>[];
      for (var i = 0; i < raw.length; i += 4) {
        final end = (i + 4 <= raw.length) ? i + 4 : raw.length;
        groups.add(raw.substring(i, end));
      }
      return groups.join('-');
    });
  }

  void wipe() => _buffer.wipe();

  @override
  String toString() => 'RecoveryKey(wiped: ${_buffer.isWiped})';

  static String _base32Encode(Uint8List data) {
    final out = StringBuffer();
    var buffer = 0;
    var bitsLeft = 0;
    for (final byte in data) {
      buffer = (buffer << 8) | byte;
      bitsLeft += 8;
      while (bitsLeft >= 5) {
        out.write(_alphabet[(buffer >> (bitsLeft - 5)) & 0x1F]);
        bitsLeft -= 5;
      }
    }
    if (bitsLeft > 0) {
      out.write(_alphabet[(buffer << (5 - bitsLeft)) & 0x1F]);
    }
    return out.toString();
  }

  static Uint8List _base32Decode(String input) {
    final out = <int>[];
    var buffer = 0;
    var bitsLeft = 0;
    for (var i = 0; i < input.length; i++) {
      final idx = _alphabet.indexOf(input[i]);
      if (idx < 0) {
        throw FormatException('Invalid Base32 character: ${input[i]}');
      }
      buffer = (buffer << 5) | idx;
      bitsLeft += 5;
      if (bitsLeft >= 8) {
        out.add((buffer >> (bitsLeft - 8)) & 0xFF);
        bitsLeft -= 8;
      }
    }
    return Uint8List.fromList(out);
  }
}

/// Encrypted copies of the Vault Key wrapped under KEK and RecoveryKey.
final class WrappedKeyBundle {
  const WrappedKeyBundle({
    required this.encryptedVaultKey,
    required this.recoveryEncryptedVaultKey,
    required this.keyVersion,
  });

  final EncryptedPayload encryptedVaultKey;
  final EncryptedPayload recoveryEncryptedVaultKey;
  final int keyVersion;
}

/// Result of Master Password rotation: new salt + auth/wrapping keys +
/// re-wrapped Vault Key (items never need re-encryption).
final class MasterPasswordRotationResult {
  const MasterPasswordRotationResult({
    required this.newSalt,
    required this.newSecrets,
    required this.newEncryptedVaultKey,
    required this.keyVersion,
  });

  final Uint8List newSalt;
  final DerivedMasterSecrets newSecrets;
  final EncryptedPayload newEncryptedVaultKey;
  final int keyVersion;
}

/// Manages 256-bit VaultKey generation, KEK/RecoveryKey wrapping, unwrapping,
/// and Master Password rotation.
final class KeyHierarchy {
  KeyHierarchy({
    required Argon2idKdf kdf,
    required AeadCipher cipher,
  }) : this._(kdf, cipher);

  KeyHierarchy._(this._kdf, this._cipher);

  static const String _kekWrapPurpose = 'vault_key_kek_v1';
  static const String _recoveryWrapPurpose = 'vault_key_recovery_v1';

  final Argon2idKdf _kdf;
  final AeadCipher _cipher;

  /// Generates a random 256-bit Vault Key (`VK`).
  SecureBuffer generateVaultKey() =>
      SecureBuffer.adopt(_cipher.randomBytes(32));

  /// Generates a random 256-bit Recovery Key (`RK`).
  RecoveryKey generateRecoveryKey() => RecoveryKey.generate();

  /// Wraps [vaultKey] with both [kek] and [recoveryKey].
  WrappedKeyBundle wrapVaultKey({
    required SecureBuffer vaultKey,
    required SecureBuffer kek,
    required RecoveryKey recoveryKey,
    required String userId,
    int keyVersion = 1,
  }) {
    if (vaultKey.length != 32) {
      throw ArgumentError.value(
        vaultKey.length,
        'vaultKey',
        'VaultKey must be 32 bytes.',
      );
    }

    final kekAad = AeadCipher.buildKeyWrapAad(
      userId: userId,
      keyVersion: keyVersion,
      purpose: _kekWrapPurpose,
    );
    final recoveryAad = AeadCipher.buildKeyWrapAad(
      userId: userId,
      keyVersion: keyVersion,
      purpose: _recoveryWrapPurpose,
    );

    final wrappedKek = vaultKey.runUnlocked(
      (vkBytes) => _cipher.encrypt(
        plaintext: vkBytes,
        key: kek,
        aad: kekAad,
      ),
    );
    final wrappedRecovery = vaultKey.runUnlocked(
      (vkBytes) => _cipher.encrypt(
        plaintext: vkBytes,
        key: recoveryKey.buffer,
        aad: recoveryAad,
      ),
    );

    return WrappedKeyBundle(
      encryptedVaultKey: wrappedKek,
      recoveryEncryptedVaultKey: wrappedRecovery,
      keyVersion: keyVersion,
    );
  }

  /// Unwraps `VaultKey` using the user's `KEK`.
  SecureBuffer unwrapVaultKeyWithKek({
    required EncryptedPayload encryptedVaultKey,
    required SecureBuffer kek,
    required String userId,
    required int keyVersion,
  }) {
    final aad = AeadCipher.buildKeyWrapAad(
      userId: userId,
      keyVersion: keyVersion,
      purpose: _kekWrapPurpose,
    );
    final vkBytes = _cipher.decrypt(
      payload: encryptedVaultKey,
      key: kek,
      aad: aad,
    );
    return SecureBuffer.adopt(vkBytes);
  }

  /// Unwraps `VaultKey` using the user's offline `RecoveryKey`.
  SecureBuffer unwrapVaultKeyWithRecoveryKey({
    required EncryptedPayload recoveryEncryptedVaultKey,
    required RecoveryKey recoveryKey,
    required String userId,
    required int keyVersion,
  }) {
    final aad = AeadCipher.buildKeyWrapAad(
      userId: userId,
      keyVersion: keyVersion,
      purpose: _recoveryWrapPurpose,
    );
    final vkBytes = _cipher.decrypt(
      payload: recoveryEncryptedVaultKey,
      key: recoveryKey.buffer,
      aad: aad,
    );
    return SecureBuffer.adopt(vkBytes);
  }

  /// Rotates the Master Password by deriving a fresh salt/MK/AuthKey/KEK and
  /// re-wrapping the existing [currentVaultKey] without re-encrypting items.
  Future<MasterPasswordRotationResult> rotateMasterPassword({
    required SecureBuffer currentVaultKey,
    required String newMasterPassword,
    required String userId,
    required int keyVersion,
    Argon2idParams params = Argon2idParams.production,
  }) async {
    final newSalt = _kdf.generateSalt(params.saltLength);
    final newSecrets = await _kdf.deriveAll(
      masterPassword: newMasterPassword,
      salt: newSalt,
      params: params,
    );
    try {
      final kekAad = AeadCipher.buildKeyWrapAad(
        userId: userId,
        keyVersion: keyVersion,
        purpose: _kekWrapPurpose,
      );
      final wrapped = currentVaultKey.runUnlocked(
        (vkBytes) => _cipher.encrypt(
          plaintext: vkBytes,
          key: newSecrets.kek,
          aad: kekAad,
        ),
      );
      return MasterPasswordRotationResult(
        newSalt: newSalt,
        newSecrets: newSecrets,
        newEncryptedVaultKey: wrapped,
        keyVersion: keyVersion,
      );
    } catch (_) {
      newSecrets.wipeAll();
      rethrow;
    }
  }

  /// Derives the SQLCipher database key from [vaultKey] via HKDF-SHA256 so
  /// biometric unlock (which unwraps `VK` without `MK`) can open local storage.
  Future<SecureBuffer> deriveLocalDbKeyFromVaultKey(SecureBuffer vaultKey) {
    return _kdf.deriveSubkey(
      rootKey: vaultKey,
      info: Argon2idKdf.localDbInfo,
      length: 32,
    );
  }
}
