import '../crypto/secure_buffer.dart';
import 'biometric_channel.dart';

/// High-level hardware-backed VaultKey storage facade over [BiometricChannel]
/// (macOS Keychain `kSecAccessControlBiometryCurrentSet` / Android KeyStore
/// `BiometricPrompt` `CryptoObject`).
final class SecureStorage {
  SecureStorage({BiometricChannel? biometricChannel})
      : _channel = biometricChannel ?? BiometricChannel();

  final BiometricChannel _channel;

  Future<bool> isBiometricAvailable() => _channel.isBiometricAvailable();

  Future<BiometricType> getBiometricType() => _channel.getBiometricType();

  Future<void> saveBiometricVaultKey(
    SecureBuffer vaultKey, {
    String localizedReason = 'Enable biometric unlock for Arcana',
  }) =>
      _channel.enableBiometricUnlock(
        vaultKey,
        localizedReason: localizedReason,
      );

  Future<SecureBuffer> readBiometricVaultKey({
    String localizedReason = 'Unlock your Arcana vault',
  }) =>
      _channel.unlockWithBiometrics(localizedReason);

  Future<void> clearBiometricVaultKey() => _channel.disableBiometricUnlock();
}
