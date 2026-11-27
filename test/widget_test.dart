import 'dart:io';

import 'package:arcana/app/app.dart';
import 'package:arcana/app/vault_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('ArcanaApp boots into Onboarding when no local vault exists',
      (WidgetTester tester) async {
    final tempDir = Directory.systemTemp.createTempSync('arcana_smoke_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final controller = VaultController.forTesting(storageDirPath: tempDir.path);
    await tester.pumpWidget(
      ArcanaApp(
        controller: controller,
        skipSplashDelay: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('One safe place.\nFor everything.'), findsOneWidget);
    expect(find.text('Get started  →'), findsOneWidget);
    controller.dispose();
  });
}
