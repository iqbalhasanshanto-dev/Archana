import 'dart:io';

import 'package:arcana/app/app.dart';
import 'package:arcana/app/theme/arcana_theme.dart';
import 'package:arcana/app/vault_controller.dart';
import 'package:arcana/core/platform/auto_lock_manager.dart';
import 'package:arcana/core/platform/biometric_channel.dart';
import 'package:arcana/core/storage/vault_models.dart';
import 'package:arcana/features/settings/settings_screen.dart';
import 'package:arcana/features/vault/item_detail_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'Biometric unlock enable/unlock/fallback and Settings security toggles',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 917));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final tempDir = Directory.systemTemp.createTempSync('arcana_phase3_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    Uint8List? wrappedKeyBytes;
    var failNextUnlock = false;
    final screenStates = <bool>[];
    final copiedCalls = <MethodCall>[];

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(BiometricChannel.defaultChannel,
            (call) async {
      switch (call.method) {
        case 'isBiometricAvailable':
          return true;
        case 'getBiometricType':
          return 'touchId';
        case 'storeBiometricVaultKey':
          final args = call.arguments as Map<Object?, Object?>;
          wrappedKeyBytes = Uint8List.fromList(args['vaultKey']! as Uint8List);
          return null;
        case 'retrieveBiometricVaultKey':
          if (failNextUnlock) {
            failNextUnlock = false;
            throw PlatformException(
              code: 'BIOMETRIC_FAILED',
              message: 'Touch ID not recognized.',
            );
          }
          if (wrappedKeyBytes == null) {
            throw PlatformException(code: 'KEY_NOT_FOUND');
          }
          return Uint8List.fromList(wrappedKeyBytes!);
        case 'deleteBiometricVaultKey':
          wrappedKeyBytes = null;
          return null;
        case 'setScreenCaptureProtected':
          final args = call.arguments as Map<Object?, Object?>;
          screenStates.add(args['protected']! as bool);
          return null;
        case 'copySensitive':
          copiedCalls.add(call);
          return null;
        case 'clearClipboardIfMatch':
          return null;
        default:
          return null;
      }
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(BiometricChannel.defaultChannel, null),
    );

    final controller = VaultController.forTesting(storageDirPath: tempDir.path);
    await tester.runAsync(() async {
      await controller.initialize(skipSplashDelay: true);
      await controller.createVault(
        fullName: 'Adam James',
        email: 'adam.james@email.com',
        masterPassword: 'ArcanaStrong!2026',
      );
      final now = DateTime.now().toUtc();
      await controller.saveItem(
        LoginItem(
          id: 'item-1',
          name: 'GitHub',
          createdAt: now,
          updatedAt: now,
          username: 'adamjames',
          password: 'VeryStrong!Password#2026',
        ),
        isNew: true,
      );
    });

    // Screen protection starts disabled during UI QA by default in initialize().
    expect(screenStates, <bool>[false]);

    // Mount SettingsScreen directly to toggle Phase 3 controls.
    await tester.pumpWidget(
      MaterialApp(
        theme: ArcanaTheme.dark(),
        home: SettingsScreen(
          controller: controller,
          onOpenActivity: () {},
          onOpenSecurityCenter: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Enable Touch ID unlock in Settings
    await tester.scrollUntilVisible(find.text('Touch ID unlock'), 200);
    await tester.tap(find.text('Touch ID unlock'));
    await tester.runAsync(() async {
      while (controller.isBusy) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();

    expect(controller.biometricsEnabled, isTrue);
    expect(wrappedKeyBytes, hasLength(32));

    // Change Auto-lock timer to Immediate
    await tester.scrollUntilVisible(find.text('Auto-lock timeout'), 200);
    await tester.tap(find.text('Auto-lock timeout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AutoLockTimeout.immediate.label));
    await tester.pumpAndSettle();
    expect(controller.autoLockTimeout, AutoLockTimeout.immediate);

    // Change Clipboard auto-clear to 15s
    await tester.tap(find.text('Clipboard auto-clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('After 15 seconds'));
    await tester.pumpAndSettle();
    expect(controller.clipboardClearSeconds, 15);

    // Toggle screen protection ON and verify ScreenGuard + state update
    await tester.scrollUntilVisible(
      find.text('Screen capture protection'),
      200,
    );
    await tester.tap(find.text('Screen capture protection'));
    await tester.pumpAndSettle();
    expect(controller.screenProtectionEnabled, isTrue);
    expect(screenStates.last, isTrue);

    // Copy password from ItemDetailScreen and verify ClipboardGuard TTL + pill
    final loginItem = controller.items.first;
    await tester.pumpWidget(
      MaterialApp(
        theme: ArcanaTheme.dark(),
        home: ItemDetailScreen(
          controller: controller,
          item: loginItem,
          onEdit: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Copy Password'));
    await tester.pump();
    expect(copiedCalls, hasLength(1));
    expect(
      (copiedCalls.first.arguments as Map<Object?, Object?>)['ttlSeconds'],
      15,
    );
    expect(find.textContaining('Password copied · clears in'), findsOneWidget);

    // Mount ArcanaApp, background the app to trigger Immediate Auto-Lock,
    // test failed biometric fallback, and then succeed biometric unlock!
    await tester.pumpWidget(
      ArcanaApp(controller: controller, skipSplashDelay: true),
    );
    await tester.runAsync(() => controller.unlockWithBiometrics());
    await tester.pumpAndSettle();
    expect(controller.stage, VaultAuthStage.unlocked);

    // Simulate OS backgrounding -> AutoLockTimeout.immediate locks SQLCipher immediately
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(controller.stage, VaultAuthStage.auth);
    expect(controller.items, isEmpty);

    // Resuming foreground renders the AuthScreen lock gate with Touch ID
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Unlock Arcana'), findsOneWidget);
    expect(find.text('Unlock with Touch ID'), findsOneWidget);

    // Failed biometric attempt stays on AuthScreen with error message & MP fallback
    failNextUnlock = true;
    await tester.tap(find.text('Unlock with Touch ID'));
    await tester.runAsync(() async {
      while (controller.isBusy) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();
    expect(controller.stage, VaultAuthStage.auth);
    expect(find.text('Touch ID not recognized.'), findsOneWidget);

    // Retry Touch ID -> succeeds and decrypts items again
    await tester.tap(find.text('Unlock with Touch ID'));
    await tester.runAsync(() async {
      while (controller.isBusy) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();
    expect(controller.stage, VaultAuthStage.unlocked);
    expect(controller.items.single.name, 'GitHub');

    controller.dispose();
  });
}
