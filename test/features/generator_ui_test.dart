import 'package:arcana/app/theme/arcana_theme.dart';
import 'package:arcana/core/crypto/password_gen.dart';
import 'package:arcana/features/generator/generator_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'GeneratorScreen generates passwords & passphrases with live controls',
      (WidgetTester tester) async {
    final generator = PasswordGenerator();

    await tester.pumpWidget(
      MaterialApp(
        theme: ArcanaTheme.dark(),
        home: Scaffold(
          body: GeneratorScreen(generator: generator),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('YOUR NEW PASSWORD'), findsOneWidget);
    expect(find.text('EXCELLENT'), findsOneWidget);
    expect(find.text('20'), findsOneWidget);

    final firstSelectable =
        tester.widget<SelectableText>(find.byType(SelectableText)).data!;
    expect(firstSelectable.length, 20);

    await tester.tap(find.text('↻  Generate another'));
    await tester.pump();
    final secondSelectable =
        tester.widget<SelectableText>(find.byType(SelectableText)).data!;
    expect(secondSelectable.length, 20);
    expect(secondSelectable, isNot(equals(firstSelectable)));

    // Switch to Passphrase mode
    await tester.tap(find.text('Passphrase'));
    await tester.pumpAndSettle();
    expect(find.text('YOUR NEW PASSPHRASE'), findsOneWidget);
    final phrase =
        tester.widget<SelectableText>(find.byType(SelectableText)).data!;
    expect(phrase.split('-').length, 5);
  });
}
