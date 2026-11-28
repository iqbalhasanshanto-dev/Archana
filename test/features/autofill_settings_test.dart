import 'dart:io';

import 'package:arcana/app/theme/arcana_theme.dart';
import 'package:arcana/app/vault_controller.dart';
import 'package:arcana/core/platform/autofill_bridge.dart';
import 'package:arcana/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'SettingsScreen toggles OS Autofill and launches System Autofill settings',
      (WidgetTester tester) async {
    final tempDir = Directory.systemTemp.createTempSync('arcana_af_ui_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    const channel = MethodChannel('com.arcana/autofill');
    final calls = <String>[];
    var systemEnabled = false;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'isAutofillEnabledBySystem') {
        return systemEnabled;
      }
      if (call.method == 'openSystemAutofillSettings') {
        systemEnabled = true;
        return true;
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final controller = VaultController.forTesting(
      storageDirPath: tempDir.path,
      autofillBridge: AutofillBridge(channel: channel),
    );
    await tester.runAsync(
      () => controller.createVault(
        fullName: 'Adam James',
        email: 'adam@arcana.dev',
        masterPassword: 'ArcanaStrong!Password2026',
      ),
    );

    await tester.binding.setSurfaceSize(const Size(412, 917));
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

    final listView = find.byType(ListView);
    await tester.dragUntilVisible(
      find.text('Set Arcana as System Autofill'),
      listView,
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();

    expect(find.text('OS AUTOFILL'), findsOneWidget);
    expect(find.text('Open system settings to enable Arcana'), findsOneWidget);

    await tester.tap(find.text('OS Autofill'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();
    expect(controller.autofillEnabled, isTrue);
    expect(calls, contains('syncAutofillIndex'));

    await tester.tap(find.text('Set Arcana as System Autofill'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();
    expect(calls, contains('openSystemAutofillSettings'));
    expect(find.text('Active system autofill provider'), findsOneWidget);

    await tester.tap(find.text('OS Autofill'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();
    expect(controller.autofillEnabled, isFalse);
    expect(calls, contains('clearAutofillIndex'));

    controller.dispose();
  });
}
