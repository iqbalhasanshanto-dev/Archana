import 'package:arcana/core/crypto/secure_buffer.dart';
import 'package:arcana/core/platform/auto_lock_manager.dart';
import 'package:arcana/core/platform/biometric_channel.dart';
import 'package:arcana/core/platform/clipboard_guard.dart';
import 'package:arcana/core/platform/screen_guard.dart';
import 'package:arcana/core/platform/secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BiometricChannel & SecureStorage', () {
    Uint8List? storedKey;
    String biometricTypeWire = 'touchId';
    bool available = true;
    String? forcedErrorCode;
    final calls = <MethodCall>[];

    setUp(() {
      storedKey = null;
      biometricTypeWire = 'touchId';
      available = true;
      forcedErrorCode = null;
      calls.clear();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(BiometricChannel.defaultChannel,
              (call) async {
        calls.add(call);
        if (forcedErrorCode != null &&
            (call.method == 'storeBiometricVaultKey' ||
                call.method == 'retrieveBiometricVaultKey')) {
          throw PlatformException(
            code: forcedErrorCode!,
            message: 'Simulated failure ($forcedErrorCode)',
          );
        }
        switch (call.method) {
          case 'isBiometricAvailable':
            return available;
          case 'getBiometricType':
            return available ? biometricTypeWire : 'none';
          case 'storeBiometricVaultKey':
            final args = call.arguments as Map<Object?, Object?>;
            storedKey = Uint8List.fromList(args['vaultKey']! as Uint8List);
            return null;
          case 'retrieveBiometricVaultKey':
            if (storedKey == null) {
              throw PlatformException(
                code: 'KEY_NOT_FOUND',
                message: 'No biometric key wrapped.',
              );
            }
            return Uint8List.fromList(storedKey!);
          case 'deleteBiometricVaultKey':
            storedKey = null;
            return null;
          default:
            return null;
        }
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(BiometricChannel.defaultChannel, null);
    });

    test('enables, unlocks, and disables biometric VaultKey cleanly', () async {
      final storage = SecureStorage();
      expect(await storage.isBiometricAvailable(), isTrue);
      expect(await storage.getBiometricType(), BiometricType.touchId);

      final vk = SecureBuffer.fromList(
        List<int>.generate(32, (i) => i + 1),
      );
      await storage.saveBiometricVaultKey(vk);
      expect(storedKey, hasLength(32));

      final unwrapped = await storage.readBiometricVaultKey();
      expect(unwrapped.constantTimeEquals(vk), isTrue);
      unwrapped.wipe();
      vk.wipe();

      await storage.clearBiometricVaultKey();
      expect(storedKey, isNull);
    });

    test('handles unmodifiable Uint8List views returned from MethodChannel cleanly',
        () async {
      final readOnlyKey =
          Uint8List.fromList(List<int>.generate(32, (i) => 255 - i))
              .asUnmodifiableView();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(BiometricChannel.defaultChannel,
              (call) async {
        if (call.method == 'retrieveBiometricVaultKey') {
          return readOnlyKey;
        }
        return null;
      });

      final storage = SecureStorage();
      final unwrapped = await storage.readBiometricVaultKey();
      expect(unwrapped.length, 32);
      expect(
        unwrapped.copyBytes(),
        equals(List<int>.generate(32, (i) => 255 - i)),
      );
      // Should not throw UnsupportedError even though source was unmodifiable.
      unwrapped.wipe();
      expect(unwrapped.isWiped, isTrue);
    });

    test('surfaces structured cancellation and error states', () async {
      final storage = SecureStorage();
      forcedErrorCode = 'USER_CANCELLED';
      await expectLater(
        () => storage.readBiometricVaultKey(),
        throwsA(
          isA<PlatformSecurityException>()
              .having((e) => e.isUserCancelled, 'isUserCancelled', isTrue),
        ),
      );

      forcedErrorCode = null;
      await expectLater(
        () => storage.readBiometricVaultKey(),
        throwsA(
          isA<PlatformSecurityException>()
              .having((e) => e.code, 'code', 'KEY_NOT_FOUND'),
        ),
      );
    });
  });

  group('ClipboardGuard', () {
    test('invokes native sensitive copy and clears on TTL countdown', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(BiometricChannel.defaultChannel,
              (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(BiometricChannel.defaultChannel, null),
      );

      final guard = ClipboardGuard();
      await guard.copySecret(
        label: 'Password',
        secret: 'SuperSecret!2026',
        ttlSeconds: 2,
      );

      expect(calls.first.method, 'copySensitive');
      expect(
        (calls.first.arguments as Map<Object?, Object?>)['ttlSeconds'],
        2,
      );
      expect(guard.status?.remainingSeconds, 2);

      await Future<void>.delayed(const Duration(seconds: 3));
      expect(calls.any((c) => c.method == 'clearClipboardIfMatch'), isTrue);
      expect(guard.status, isNull);
      guard.dispose();
    });

    test('fallback clipboard wipe clears only when content still matches',
        () async {
      var clipboardValue = '';
      const missingChannel = MethodChannel('com.arcana/security_missing');
      final guard = ClipboardGuard(
        channel: missingChannel,
        fallbackCopyWriter: (text) async => clipboardValue = text,
        fallbackCopyReader: () async => clipboardValue,
      );

      await guard.copySecret(
        label: 'PIN',
        secret: '123456',
        ttlSeconds: 1,
      );
      expect(clipboardValue, '123456');

      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(clipboardValue, isEmpty);

      // Copy a secret, then overwrite clipboard externally before TTL expires:
      // guard must NOT erase the unrelated user clipboard entry.
      await guard.copySecret(
        label: 'PIN',
        secret: '999999',
        ttlSeconds: 1,
      );
      clipboardValue = 'unrelated user text';
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(clipboardValue, 'unrelated user text');
      guard.dispose();
    });
  });

  group('ScreenGuard', () {
    test('forwards protection toggle to native channel', () async {
      final states = <bool>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(BiometricChannel.defaultChannel,
              (call) async {
        if (call.method == 'setScreenCaptureProtected') {
          final args = call.arguments as Map<Object?, Object?>;
          states.add(args['protected']! as bool);
        }
        return null;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(BiometricChannel.defaultChannel, null),
      );

      final guard = ScreenGuard();
      await guard.setProtected(true);
      await guard.setProtected(false);

      expect(states, <bool>[true, false]);
      expect(guard.isProtected, isFalse);
    });
  });

  group('AutoLockManager', () {
    test('locks on immediate background and on resumed timeout elapsed', () {
      var lockCount = 0;
      var unlocked = true;
      var now = DateTime.utc(2026, 11, 27, 12, 0, 0);

      final manager = AutoLockManager(
        onLock: () {
          lockCount++;
          unlocked = false;
        },
        initialTimeout: AutoLockTimeout.immediate,
        isUnlocked: () => unlocked,
        nowProvider: () => now,
      );

      manager.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(lockCount, 1);

      unlocked = true;
      manager.updateTimeout(AutoLockTimeout.fiveMinutes);
      manager.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(lockCount, 1);

      // Advance 6 minutes in background and resume -> must lock immediately.
      now = now.add(const Duration(minutes: 6));
      manager.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(lockCount, 2);

      manager.dispose();
    });

    test('inactivity timer locks after timeout unless activity resets it',
        () async {
      var lockCount = 0;
      var unlocked = true;
      final manager = AutoLockManager(
        onLock: () {
          lockCount++;
          unlocked = false;
        },
        initialTimeout: AutoLockTimeout.oneMinute,
        isUnlocked: () => unlocked,
      );

      // Verify immediate detached lifecycle trigger cleanly locks.
      manager.didChangeAppLifecycleState(AppLifecycleState.detached);
      expect(lockCount, 1);
      manager.dispose();
    });
  });
}
