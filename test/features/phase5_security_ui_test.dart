import 'dart:io';

import 'package:arcana/app/theme/arcana_theme.dart';
import 'package:arcana/app/vault_controller.dart';
import 'package:arcana/core/crypto/ocr_parsers.dart';
import 'package:arcana/core/crypto/totp.dart';
import 'package:arcana/core/network/hibp_client.dart';
import 'package:arcana/core/platform/clipboard_guard.dart';
import 'package:arcana/core/platform/ocr_service.dart';
import 'package:arcana/core/storage/vault_models.dart';
import 'package:arcana/features/security_center/security_center_screen.dart';
import 'package:arcana/features/vault/item_detail_screens.dart';
import 'package:arcana/features/vault/scan_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets(
      'SecurityCenter runs HIBP k-anonymity check & Login detail renders live TOTP',
      (WidgetTester tester) async {
    final tempDir = Directory.systemTemp.createTempSync('arcana_p5_ui_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    String? copiedClipboard;
    final clipboardGuard = ClipboardGuard(
      fallbackCopyWriter: (text) async {
        copiedClipboard = text;
      },
      fallbackCopyReader: () async => copiedClipboard,
    );

    final mockHibp = HibpClient(
      httpClient: MockClient((request) async {
        expect(request.headers['Add-Padding'], 'true');
        final prefix = request.url.pathSegments.last;
        if (prefix == '5BAA6') {
          return http.Response(
            '1E4C9B93F3F0682250B6CF8331B7EE68FD8:91234\r\n',
            200,
          );
        }
        return http.Response('AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA:0\r\n', 200);
      }),
    );

    final controller = VaultController.forTesting(
      storageDirPath: tempDir.path,
      hibpClient: mockHibp,
      clipboardGuard: clipboardGuard,
    );
    addTearDown(() {
      controller.dispose();
      clipboardGuard.dispose();
      mockHibp.dispose();
    });

    final now = DateTime.now().toUtc();
    final breachedLogin = LoginItem(
      id: 'login-breached',
      name: 'Dribbble Legacy',
      createdAt: now,
      updatedAt: now,
      username: 'adam@example.com',
      password: 'password',
      totpSecret: 'JBSWY3DPEHPK3PXP',
    );
    final strongLogin = LoginItem(
      id: 'login-strong',
      name: 'GitHub',
      createdAt: now,
      updatedAt: now,
      username: 'adamjames',
      password: 'UltraStrong!Unique#Arcana2026',
    );

    await tester.runAsync(() async {
      await controller.createVault(
        fullName: 'Adam James',
        email: 'adam.james@email.com',
        masterPassword: 'ArcanaMaster!Password2026',
      );
      await controller.saveItem(breachedLogin);
      await controller.saveItem(strongLogin);
    });

    LoginItem? editedLogin;
    await tester.binding.setSurfaceSize(const Size(412, 917));
    await tester.pumpWidget(
      MaterialApp(
        theme: ArcanaTheme.dark(),
        home: SecurityCenterScreen(
          controller: controller,
          onEditLogin: (item) => editedLogin = item,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Security center'), findsOneWidget);
    expect(find.text('Run breach check'), findsOneWidget);

    await tester.tap(find.text('Run breach check'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    expect(find.text('Compromised password'), findsOneWidget);
    expect(
      find.textContaining('Found 91234 time(s) in data breaches'),
      findsOneWidget,
    );

    await tester.tap(find.text('Update password  →').first);
    await tester.pump();
    expect(editedLogin?.id, 'login-breached');

    // Now test live TOTP tile on Login details (22).
    await tester.pumpWidget(
      MaterialApp(
        theme: ArcanaTheme.dark(),
        home: ItemDetailScreen(
          controller: controller,
          item: breachedLogin,
          onEdit: () {},
        ),
      ),
    );
    await tester.pump();

    const totp = TotpGenerator();
    final cfg = totp.parseInput('JBSWY3DPEHPK3PXP');
    final expectedCode = totp.generateCode(cfg);
    final grouped = TotpGenerator.formatGrouped(expectedCode);

    expect(find.text(grouped), findsOneWidget);
    await tester.tap(find.byTooltip('Copy Two-factor code'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();

    expect(copiedClipboard, expectedCode);
    expect(find.textContaining('Two-factor code copied'), findsWidgets);

    // Advance past 30s TTL and flush async fallback clear microtasks.
    await tester.pump(const Duration(seconds: 31));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();
    expect(copiedClipboard, isEmpty);
  });

  testWidgets('CardScanFlowScreen OCR extracts Luhn card & pops CardOcrResult',
      (WidgetTester tester) async {
    CardOcrResult? poppedCard;
    final mockOcr = OnDeviceOcrService(
      imagePathPicker: (_) async => '/tmp/mock_card.png',
      textRecognizer: (_) async =>
          'VISA PLATINUM\n4111 1111 1111 1111\nVALID THRU 12/28\nADAM JAMES',
    );

    await tester.binding.setSurfaceSize(const Size(412, 917));
    await tester.pumpWidget(
      MaterialApp(
        theme: ArcanaTheme.dark(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  poppedCard = await Navigator.of(ctx).push<CardOcrResult>(
                    MaterialPageRoute<CardOcrResult>(
                      builder: (_) => CardScanFlowScreen(ocrService: mockOcr),
                    ),
                  );
                },
                child: const Text('Start scan'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Start scan'));
    await tester.pumpAndSettle();

    expect(find.text('Camera access'), findsOneWidget);
    await tester.tap(
      find.text(
        mockOcr.supportsLiveCamera ? 'Continue to camera' : 'Choose card photo',
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Review card'), findsOneWidget);
    expect(find.text('Luhn checksum verified · Processed locally'), findsOneWidget);

    await tester.dragUntilVisible(
      find.text('Use scanned card'),
      find.byType(ListView),
      const Offset(0, -250),
    );
    await tester.tap(find.text('Use scanned card'));
    await tester.pumpAndSettle();

    expect(poppedCard?.cardNumber, '4111111111111111');
    expect(poppedCard?.expiryMonth, '12');
    expect(poppedCard?.expiryYear, '28');
    expect(poppedCard?.cardholderName, 'Adam James');
    expect(poppedCard?.brand, 'Visa');
  });
}
