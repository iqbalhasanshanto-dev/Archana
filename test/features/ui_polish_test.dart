import 'dart:io';

import 'package:arcana/app/arcana_shell.dart';
import 'package:arcana/app/theme/arcana_theme.dart';
import 'package:arcana/app/vault_controller.dart';
import 'package:arcana/shared/widgets/arcana_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'Quick action blur + FAB morph, smooth nav pill transition, and Folders surfaced in Vault',
      (WidgetTester tester) async {
    final tempDir = Directory.systemTemp.createTempSync('arcana_ui_polish_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final controller = VaultController.forTesting(storageDirPath: tempDir.path);
    await tester.runAsync(() async {
      await controller.createVault(
        fullName: 'Adam James',
        email: 'adam.james@email.com',
        masterPassword: 'ArcanaStrong!2026',
      );
      await controller.saveFolder(name: 'Work');
    });

    await tester.binding.setSurfaceSize(const Size(412, 917));
    await tester.pumpWidget(
      MaterialApp(
        theme: ArcanaTheme.light(),
        darkTheme: ArcanaTheme.dark(),
        themeMode: ThemeMode.dark,
        home: ArcanaShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    // Verify FAB initial rotation (0.0 turns = '+').
    final initialRotation =
        tester.widget<AnimatedRotation>(find.byType(AnimatedRotation));
    expect(initialRotation.turns, 0.0);
    expect(find.byType(QuickActionMenuOverlay), findsNothing);

    // Tap '+' FAB -> BackdropFilter blur & QuickActionMenuOverlay appear, FAB rotates to 'x'.
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(QuickActionMenuOverlay), findsOneWidget);
    expect(find.byType(BackdropFilter), findsOneWidget);
    final openRotation =
        tester.widget<AnimatedRotation>(find.byType(AnimatedRotation));
    expect(openRotation.turns, 0.125);
    expect(find.text('Login'), findsOneWidget);
    expect(find.text('Folder'), findsOneWidget);

    // Dismiss via '+' / 'x' FAB -> overlay unmounts cleanly.
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(QuickActionMenuOverlay), findsNothing);
    expect(
      tester.widget<AnimatedRotation>(find.byType(AnimatedRotation)).turns,
      0.0,
    );

    // Verify bottom nav sliding pill transitions smoothly across Overview -> Vault -> Generator.
    final pillBefore =
        tester.widget<AnimatedPositioned>(find.byType(AnimatedPositioned));
    expect(pillBefore.left, 0.0);

    await tester.tap(find.text('Vault'));
    await tester.pumpAndSettle();
    final pillVault =
        tester.widget<AnimatedPositioned>(find.byType(AnimatedPositioned));
    expect(pillVault.left, greaterThan(0.0));

    // Verify Folders chip is surfaced directly at top level AND FOLDERS strip shows in All view.
    expect(find.text('Folders'), findsOneWidget);
    expect(find.text('FOLDERS'), findsOneWidget);
    expect(find.text('Work'), findsOneWidget);

    // Tap top-level Folders filter chip -> lists folder rows cleanly.
    await tester.ensureVisible(find.text('Folders'));
    await tester.tap(find.text('Folders'));
    await tester.pumpAndSettle();
    expect(find.text('Work'), findsOneWidget);

    // Switch to Generator tab -> sliding pill moves further right without errors.
    await tester.tap(find.text('Generator'));
    await tester.pumpAndSettle();
    final pillGen =
        tester.widget<AnimatedPositioned>(find.byType(AnimatedPositioned));
    expect(pillGen.left, greaterThan(pillVault.left!));
    expect(tester.takeException(), isNull);
  });
}
