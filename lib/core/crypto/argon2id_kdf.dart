import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

import 'secure_buffer.dart';

/// Parameters for Argon2id key derivation.
final class Argon2idParams {
  const Argon2idParams({
    required this.memoryKiB,
    required this.iterations,
    required this.parallelism,
    this.hashLength = 32,
    this.saltLength = 16,
  });

  /// Production OWASP/Architecture-locked parameters:
  /// 64 MiB memory, 3 iterations, 4 lanes, 32-byte key, 16-byte salt.
  static const Argon2idParams production = Argon2idParams(
    memoryKiB: 65536,
    iterations: 3,
    parallelism: 4,
    hashLength: 32,
    saltLength: 16,
  );

  /// Lightweight parameters strictly for fast unit-test execution when not
  /// benchmarking production cost.
  static const Argon2idParams fastForTest = Argon2idParams(
    memoryKiB: 1024,
    iterations: 1,
    parallelism: 2,
    hashLength: 32,
    saltLength: 16,
  );

  factory Argon2idParams.fromJson(Map<String, dynamic> json) {
    return Argon2idParams(
      memoryKiB: (json['m'] as num).toInt(),
      iterations: (json['t'] as num).toInt(),
      parallelism: (json['p'] as num).toInt(),
      hashLength: (json['hashLength'] as num?)?.toInt() ?? 32,
      saltLength: (json['saltLength'] as num?)?.toInt() ?? 16,
    );
  }

  final int memoryKiB;
  final int iterations;
  final int parallelism;
  final int hashLength;
  final int saltLength;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'alg': 'argon2id',
        'm': memoryKiB,
        't': iterations,
        'p': parallelism,
        'hashLength': hashLength,
        'saltLength': saltLength,
      };
}

/// Bundle of domain-separated keys derived from a user's Master Password.
final class DerivedMasterSecrets {
  DerivedMasterSecrets({
    required this.masterKey,
    required this.authKey,
    required this.kek,
    required this.localDbKey,
  });

  final SecureBuffer masterKey;
  final SecureBuffer authKey;
  final SecureBuffer kek;
  final SecureBuffer localDbKey;

  /// Zeroizes every derived key buffer in memory.
  void wipeAll() {
    masterKey.wipe();
    authKey.wipe();
    kek.wipe();
    localDbKey.wipe();
  }

  @override
  String toString() => 'DerivedMasterSecrets(wiped: ${masterKey.isWiped})';
}

/// Zero-knowledge KDF using Unicode NFKC + Argon2id + HKDF-SHA256.
final class Argon2idKdf {
  Argon2idKdf({Random? secureRandom})
      : _random = secureRandom ?? Random.secure();

  static const String authInfo = 'arcana-auth-v1';
  static const String kekInfo = 'arcana-kek-v1';
  static const String localDbInfo = 'arcana-local-db-v1';

  final Random _random;

  /// Normalizes a master password using Unicode NFKC so equivalent codepoints
  /// across macOS and Android derive identical keys.
  String normalizePassword(String password) => unorm.nfkc(password);

  /// Generates a cryptographically secure random salt.
  Uint8List generateSalt([int length = 16]) {
    if (length < 16) {
      throw ArgumentError.value(length, 'length', 'Salt must be >= 16 bytes');
    }
    return Uint8List.fromList(
      List<int>.generate(length, (_) => _random.nextInt(256)),
    );
  }

  /// Derives the 256-bit MasterKey (`MK`) from [masterPassword] and [salt].
  Future<SecureBuffer> deriveMasterKey({
    required String masterPassword,
    required Uint8List salt,
    Argon2idParams params = Argon2idParams.production,
  }) async {
    if (masterPassword.isEmpty) {
      throw ArgumentError('Master password cannot be empty.');
    }
    if (salt.length < 8) {
      throw ArgumentError.value(
        salt.length,
        'salt',
        'Salt must be at least 8 bytes.',
      );
    }

    final normalized = normalizePassword(masterPassword);
    final passwordBytes = Uint8List.fromList(utf8.encode(normalized));
    try {
      final algorithm = Argon2id(
        parallelism: params.parallelism,
        memory: params.memoryKiB,
        iterations: params.iterations,
        hashLength: params.hashLength,
      );
      final derived = await algorithm.deriveKey(
        secretKey: SecretKeyData(passwordBytes, overwriteWhenDestroyed: true),
        nonce: salt,
      );
      final extracted = await derived.extract();
      try {
        return SecureBuffer.fromList(extracted.bytes);
      } finally {
        extracted.destroy();
      }
    } finally {
      passwordBytes.fillRange(0, passwordBytes.length, 0);
    }
  }

  /// Derives a domain-separated subkey via HKDF-SHA256.
  Future<SecureBuffer> deriveSubkey({
    required SecureBuffer rootKey,
    required String info,
    Uint8List? salt,
    int length = 32,
  }) async {
    final hkdf = Hkdf(
      hmac: Hmac.sha256(),
      outputLength: length,
    );
    final keyBytes = rootKey.copyBytes();
    final inputKey = SecretKeyData(keyBytes, overwriteWhenDestroyed: true);
    try {
      final derived = await hkdf.deriveKey(
        secretKey: inputKey,
        nonce: salt ?? const <int>[],
        info: utf8.encode(info),
      );
      final extracted = await derived.extract();
      try {
        return SecureBuffer.fromList(extracted.bytes);
      } finally {
        extracted.destroy();
      }
    } finally {
      inputKey.destroy();
      keyBytes.fillRange(0, keyBytes.length, 0);
    }
  }

  /// Derives `MK` and all separated subkeys (`AuthKey`, `KEK`, `LocalDBKey`).
  Future<DerivedMasterSecrets> deriveAll({
    required String masterPassword,
    required Uint8List salt,
    Argon2idParams params = Argon2idParams.production,
  }) async {
    final masterKey = await deriveMasterKey(
      masterPassword: masterPassword,
      salt: salt,
      params: params,
    );
    try {
      final authKey = await deriveSubkey(rootKey: masterKey, info: authInfo);
      final kek = await deriveSubkey(rootKey: masterKey, info: kekInfo);
      final localDbKey = await deriveSubkey(
        rootKey: masterKey,
        info: localDbInfo,
      );
      return DerivedMasterSecrets(
        masterKey: masterKey,
        authKey: authKey,
        kek: kek,
        localDbKey: localDbKey,
      );
    } catch (_) {
      masterKey.wipe();
      rethrow;
    }
  }
}
