import 'dart:io';

import 'package:arcana/app/app.dart';
import 'package:arcana/app/vault_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pumpUntilNotBusy(
  WidgetTester tester,
  VaultController controller,
) async {
  for (var i = 0; i < 200 && controller.isBusy; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 10));
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
      'Onboarding validates Master Password, backs up RecoveryKey, switches theme, and locks/unlocks',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 917));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final tempDir = Directory.systemTemp.createTempSync('arcana_onboard_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final controller = VaultController.forTesting(storageDirPath: tempDir.path);
    await tester.pumpWidget(
      ArcanaApp(controller: controller, skipSplashDelay: true),
    );
    await tester.pumpAndSettle();

    // 02 · Onboarding -> Get started
    await tester.tap(find.text('Get started  →'));
    await tester.pumpAndSettle();

    // 04 · Verification (interactive 6 boxes empty, local skip available)
    expect(find.text('246817'), findsNothing);
    await tester.enterText(
      find.byType(TextField).first,
      'adam.james@email.com',
    );
    await tester.pump();
    await tester.tap(
      find.text('Skip email verification (local/personal vault)'),
    );
    await tester.pumpAndSettle();

    // 05 · Personal details validation errors on empty/short password
    await tester.tap(find.text('Continue  →'));
    await tester.pump();
    expect(find.text('Full name is required.'), findsOneWidget);
    expect(
      find.text('Master password must be at least 12 characters.'),
      findsOneWidget,
    );

    // Fill valid profile + master password
    final textFields = find.byType(TextField);
    await tester.enterText(textFields.at(0), 'Adam James');
    await tester.enterText(textFields.at(1), 'ArcanaStrong!2026');
    await tester.enterText(textFields.at(2), 'ArcanaStrong!2026');
    await tester.pump();

    await tester.tap(find.text('Continue  →'));
    await _pumpUntilNotBusy(tester, controller);

    // RecoveryKey backup confirmation
    expect(find.text('Save your\nrecovery key.'), findsOneWidget);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.text('Continue  →'));
    await tester.pumpAndSettle();

    // 06/07 · Appearance -> pick Light theme and continue
    expect(find.text('Your vault.\nYour vibe.'), findsOneWidget);
    await tester.tap(find.text('Light'));
    await tester.pump();
    expect(controller.themeMode, ThemeMode.light);

    await tester.tap(find.text('Continue  →'));
    await tester.pumpAndSettle();

    // 09 · Overview unlocked
    expect(find.text('Adam James'), findsOneWidget);
    expect(find.text('VAULT HEALTH'), findsOneWidget);

    // Lock vault -> lands on AuthScreen -> unlock with Master Password
    controller.lockVault();
    await tester.pumpAndSettle();
    expect(find.text('Unlock Arcana'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(1), 'ArcanaStrong!2026');
    await tester.tap(find.text('Unlock vault  →'));
    await _pumpUntilNotBusy(tester, controller);

    expect(find.text('VAULT HEALTH'), findsOneWidget);
    controller.dispose();
  });
}
