import 'package:arcana/app/theme/arcana_theme.dart';
import 'package:arcana/app/vault_controller.dart';
import 'package:arcana/shared/widgets/arcana_logo.dart';
import 'package:arcana/shared/widgets/arcana_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'ArcanaBottomNavBar fits narrow mobile widths and high text scale without overflow',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: ArcanaTheme.dark(),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 800),
            textScaler: TextScaler.linear(1.3),
          ),
          child: Scaffold(
            body: const Center(child: ArcanaLogoMark(size: 96)),
            bottomNavigationBar: ArcanaBottomNavBar(
              currentTab: ArcanaTab.overview,
              onSelectTab: (_) {},
              onTapAdd: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Overview'), findsOneWidget);
    expect(find.text('Vault'), findsOneWidget);
    expect(find.text('Generator'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
