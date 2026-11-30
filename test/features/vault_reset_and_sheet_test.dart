import 'dart:io';

import 'package:arcana/app/app.dart';
import 'package:arcana/app/theme/arcana_theme.dart';
import 'package:arcana/app/vault_controller.dart';
import 'package:arcana/core/platform/autofill_bridge.dart';
import 'package:arcana/core/platform/biometric_channel.dart';
import 'package:arcana/core/storage/vault_models.dart';
import 'package:arcana/features/settings/settings_screen.dart';
import 'package:arcana/shared/widgets/arcana_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  testWidgets(
      'showAddItemSheet scrolls cleanly without 45px bottom overflow on compact phones',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    QuickCreateAction? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: ArcanaTheme.dark(),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 640),
            textScaler: TextScaler.linear(1.2),
          ),
          child: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    picked = await showAddItemSheet(ctx);
                  },
                  child: const Text('Open add sheet'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open add sheet'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Add to your vault'), findsOneWidget);
    expect(find.text('Folder'), findsOneWidget);

    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();
    expect(picked, QuickCreateAction.login);
  });

  testWidgets(
      'SettingsScreen Log out / Delete local vault data purges DB, prefs, biometrics, autofill, and returns to onboarding',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 917));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final tempDir = Directory.systemTemp.createTempSync('arcana_logout_test_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    final securityCalls = <String>[];
    final autofillCalls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(BiometricChannel.defaultChannel, (call) async {
      securityCalls.add(call.method);
      if (call.method == 'isBiometricAvailable') return true;
      if (call.method == 'getBiometricType') return 'biometrics';
      return null;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AutofillBridge.defaultChannel, (call) async {
      autofillCalls.add(call.method);
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(BiometricChannel.defaultChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AutofillBridge.defaultChannel, null);
    });

    final controller = VaultController.forTesting(storageDirPath: tempDir.path);
    addTearDown(controller.dispose);

    await tester.runAsync(() async {
      await controller.initialize(skipSplashDelay: true);
      await controller.createVault(
        fullName: 'Adam James',
        email: 'adam@arcana.dev',
        masterPassword: 'ArcanaMaster!Password2026',
      );
      await controller.setScreenProtectionEnabled(true);
      await controller.saveItem(
        LoginItem(
          id: 'login-1',
          name: 'GitHub',
          createdAt: DateTime.now().toUtc(),
          updatedAt: DateTime.now().toUtc(),
          username: 'adamjames',
          password: 'UniquePassword!2026',
        ),
        isNew: true,
      );
    });

    expect(File(p.join(tempDir.path, 'arcana_vault.db')).existsSync(), isTrue);
    expect(File(p.join(tempDir.path, 'vault_meta.json')).existsSync(), isTrue);
    expect(File(p.join(tempDir.path, 'vault_prefs.json')).existsSync(), isTrue);

    await tester.pumpWidget(
      ArcanaApp(controller: controller, skipSplashDelay: true),
    );
    await tester.pumpAndSettle();

    // Navigate via top-right profile/settings button or push SettingsScreen to test full router flow.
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

    await tester.dragUntilVisible(
      find.text('Log out / Delete local vault data'),
      find.byType(ListView),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Log out / Delete local vault data'));
    await tester.pumpAndSettle();

    expect(find.text('Delete local vault data?'), findsOneWidget);
    await tester.tap(find.text('Delete local data'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(controller.stage, VaultAuthStage.onboarding);
    expect(controller.hasExistingVault, isFalse);
    expect(controller.items, isEmpty);
    expect(securityCalls, contains('deleteBiometricVaultKey'));
    expect(autofillCalls, contains('clearAutofillIndex'));
    expect(File(p.join(tempDir.path, 'arcana_vault.db')).existsSync(), isFalse);
    expect(File(p.join(tempDir.path, 'vault_meta.json')).existsSync(), isFalse);
    expect(File(p.join(tempDir.path, 'vault_prefs.json')).existsSync(), isFalse);

    // Remounting ArcanaApp renders OnboardingScreen (`Get started  →`) cleanly.
    await tester.pumpWidget(
      ArcanaApp(controller: controller, skipSplashDelay: true),
    );
    await tester.pumpAndSettle();
    expect(find.text('Get started  →'), findsOneWidget);
  });
}
