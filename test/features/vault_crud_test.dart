import 'dart:io';

import 'package:arcana/app/arcana_shell.dart';
import 'package:arcana/app/theme/arcana_theme.dart';
import 'package:arcana/app/theme/arcana_tokens.dart';
import 'package:arcana/app/vault_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'Vault CRUD, required name validation, search, and Dark/Light + Desktop layout',
      (WidgetTester tester) async {
    final tempDir = Directory.systemTemp.createTempSync('arcana_vault_ui_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final controller = VaultController.forTesting(storageDirPath: tempDir.path);
    await tester.runAsync(
      () => controller.createVault(
        fullName: 'Adam James',
        email: 'adam.james@email.com',
        masterPassword: 'ArcanaStrong!2026',
      ),
    );

    // Test Mobile Dark Theme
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

    // Verify Dark theme canvas token (#000000)
    final darkScaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(Theme.of(tester.element(find.byType(Scaffold).first)).scaffoldBackgroundColor,
        ArcanaColors.dark.canvas);
    expect(darkScaffold.body, isNotNull);

    // Open Quick Action Menu -> Login
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();

    // Verify 43 · Required item name validation
    final saveButton = find.text('Save login');
    await tester.dragUntilVisible(
      saveButton,
      find.byType(ListView),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pump();
    await tester.dragUntilVisible(
      find.text(
        'Item name is required. This name appears in your vault, search, and activity.',
      ),
      find.byType(ListView),
      const Offset(0, 300),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Item name is required. This name appears in your vault, search, and activity.',
      ),
      findsOneWidget,
    );

    // Fill Login fields and save
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'GitHub — Personal');
    await tester.enterText(fields.at(1), 'adamjames');
    await tester.enterText(fields.at(2), 'SuperSecret!2026#XYZ');
    await tester.enterText(fields.at(3), 'https://github.com');
    await tester.dragUntilVisible(
      saveButton,
      find.byType(ListView),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    // Switch to Vault tab and search
    await tester.tap(find.text('Vault'));
    await tester.pumpAndSettle();
    expect(find.text('GitHub — Personal'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'github');
    await tester.pump();
    expect(find.text('GitHub — Personal'), findsOneWidget);

    // Open Login details
    await tester.tap(find.text('GitHub — Personal'));
    await tester.pumpAndSettle();
    expect(find.text('Login details'), findsOneWidget);
    expect(find.text('adamjames'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pumpAndSettle();

    // Test Light Theme + macOS Desktop split-pane layout (1200x800)
    await tester.binding.setSurfaceSize(null);
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('desktop_light'),
        theme: ArcanaTheme.light(),
        darkTheme: ArcanaTheme.dark(),
        themeMode: ThemeMode.light,
        home: ArcanaShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      Theme.of(tester.element(find.byType(Scaffold).first))
          .scaffoldBackgroundColor,
      ArcanaColors.light.canvas,
    );
    // Desktop sidebar + split-pane detail view both visible simultaneously
    expect(find.text('New item'), findsOneWidget);
    expect(find.text('Login details'), findsOneWidget);

    controller.dispose();
  });
}
