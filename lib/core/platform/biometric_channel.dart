import 'package:flutter/services.dart';

import '../crypto/secure_buffer.dart';

/// Supported hardware biometric modalities exposed by `com.arcana/security`.
enum BiometricType {
  touchId,
  biometrics,
  none;

  static BiometricType fromWire(String? raw) => switch (raw) {
        'touchId' => BiometricType.touchId,
        'biometrics' => BiometricType.biometrics,
        _ => BiometricType.none,
      };

  String get displayName => switch (this) {
        BiometricType.touchId => 'Touch ID',
        BiometricType.biometrics => 'Biometrics',
        BiometricType.none => 'Biometrics',
      };
}

/// Structured exception thrown when native biometric or keychain/keystore
/// operations fail or are cancelled by the user.
final class PlatformSecurityException implements Exception {
  const PlatformSecurityException({
    required this.code,
    required this.message,
  });

  final String code;
  final String message;

  bool get isUserCancelled =>
      code == 'USER_CANCELLED' || code == 'BIOMETRIC_CANCELLED';

  @override
  String toString() => 'PlatformSecurityException($code): $message';
}

/// Bridge to the native `com.arcana/security` MethodChannel on macOS & Android.
///
/// Strictly wraps hardware-backed `VaultKey` storage (`Keychain` + `LAContext`
/// on macOS; `AndroidKeyStore` + `BiometricPrompt` on Android). The Master
/// Password NEVER crosses this channel.
final class BiometricChannel {
  BiometricChannel({MethodChannel? channel})
      : _channel = channel ?? defaultChannel;

  static const String channelName = 'com.arcana/security';
  static const MethodChannel defaultChannel = MethodChannel(channelName);

  final MethodChannel _channel;

  Future<bool> isBiometricAvailable() async {
    try {
      final result = await _channel.invokeMethod<bool>('isBiometricAvailable');
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<BiometricType> getBiometricType() async {
    try {
      final result = await _channel.invokeMethod<String>('getBiometricType');
      return BiometricType.fromWire(result);
    } on MissingPluginException {
      return BiometricType.none;
    } on PlatformException {
      return BiometricType.none;
    }
  }

  /// Stores [vaultKey] in native hardware-backed biometric-gated storage.
  Future<void> enableBiometricUnlock(
    SecureBuffer vaultKey, {
    String localizedReason = 'Enable biometric unlock for Arcana',
  }) async {
    if (vaultKey.isWiped || vaultKey.length != 32) {
      throw ArgumentError('VaultKey must be an active 32-byte SecureBuffer.');
    }

    final payload = vaultKey.copyBytes();
    try {
      await _channel.invokeMethod<void>(
        'storeBiometricVaultKey',
        <String, Object?>{
          'vaultKey': payload,
          'localizedReason': localizedReason,
        },
      );
    } on MissingPluginException {
      throw const PlatformSecurityException(
        code: 'UNSUPPORTED',
        message: 'Biometric security channel is unavailable on this platform.',
      );
    } on PlatformException catch (e) {
      throw PlatformSecurityException(
        code: e.code,
        message: e.message ?? 'Unable to enable biometric unlock.',
      );
    } finally {
      payload.fillRange(0, payload.length, 0);
    }
  }

  /// Prompts native biometrics and returns the unwrapped 256-bit `VaultKey`
  /// wrapped inside a [SecureBuffer].
  Future<SecureBuffer> unlockWithBiometrics(String localizedReason) async {
    Uint8List? rawBytes;
    Uint8List? mutableCopy;
    try {
      rawBytes = await _channel.invokeMethod<Uint8List>(
        'retrieveBiometricVaultKey',
        <String, Object?>{'localizedReason': localizedReason},
      );
      if (rawBytes == null || rawBytes.length != 32) {
        throw const PlatformSecurityException(
          code: 'INVALID_KEY',
          message: 'Biometric unlock returned an invalid vault key.',
        );
      }
      mutableCopy = Uint8List.fromList(rawBytes);
      return SecureBuffer.fromList(mutableCopy, wipeSource: true);
    } on MissingPluginException {
      throw const PlatformSecurityException(
        code: 'UNSUPPORTED',
        message: 'Biometric security channel is unavailable on this platform.',
      );
    } on PlatformException catch (e) {
      throw PlatformSecurityException(
        code: e.code,
        message: e.message ?? 'Biometric authentication failed.',
      );
    } finally {
      mutableCopy?.fillRange(0, mutableCopy.length, 0);
      if (rawBytes != null) {
        try {
          rawBytes.fillRange(0, rawBytes.length, 0);
        } on UnsupportedError {
          // Codec buffer returned from native MethodChannel may be unmodifiable.
        }
      }
    }
  }

  /// Purges any biometric-wrapped `VaultKey` from Keychain / AndroidKeyStore.
  Future<void> disableBiometricUnlock() async {
    try {
      await _channel.invokeMethod<void>('deleteBiometricVaultKey');
    } on MissingPluginException {
      // No-op when running on unsupported test/non-native hosts.
    } on PlatformException catch (e) {
      throw PlatformSecurityException(
        code: e.code,
        message: e.message ?? 'Unable to remove biometric key.',
      );
    }
  }
}
