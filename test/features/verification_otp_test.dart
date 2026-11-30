import 'dart:convert';
import 'dart:io';

import 'package:arcana/app/theme/arcana_theme.dart';
import 'package:arcana/app/vault_controller.dart';
import 'package:arcana/core/network/api_client.dart';
import 'package:arcana/features/onboarding/verification_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets(
      'VerificationScreen supports interactive 6-digit boxes, Send/Resend OTP, and local skip',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 917));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final tempDir = Directory.systemTemp.createTempSync('arcana_otp_ui_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    var sendCount = 0;
    var unconfigured = false;
    final mockApi = SyncApiClient(
      httpClient: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (request.url.path == '/v1/auth/send-otp') {
          if (unconfigured) {
            return http.Response(
              jsonEncode({
                'error': {
                  'code': 'OTP_EMAIL_NOT_CONFIGURED',
                  'message': 'No Resend key.',
                },
              }),
              503,
            );
          }
          sendCount++;
          expect(body['email'], 'adam@arcana.app');
          return http.Response(
            jsonEncode({
              'sent': true,
              'delivery': 'email',
              'expires_in_seconds': 600,
            }),
            200,
          );
        }
        if (request.url.path == '/v1/auth/verify-otp') {
          expect(body['email'], 'adam@arcana.app');
          expect(body['code'], '739204');
          return http.Response(
            jsonEncode({'verified': true, 'email': 'adam@arcana.app'}),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    final controller = VaultController.forTesting(
      storageDirPath: tempDir.path,
      apiClient: mockApi,
    );
    addTearDown(() {
      controller.dispose();
      mockApi.dispose();
    });

    String? verifiedEmail;
    await tester.pumpWidget(
      MaterialApp(
        theme: ArcanaTheme.dark(),
        home: VerificationScreen(
          controller: controller,
          email: '',
          onBack: () {},
          onVerified: (email) => verifiedEmail = email,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // No hardcoded '246817' and no separate edit field below the 6 boxes.
    expect(find.text('246817'), findsNothing);
    expect(find.text('Edit 6-digit code'), findsNothing);
    for (var i = 0; i < 6; i++) {
      expect(find.byKey(ValueKey<String>('otp_box_$i')), findsOneWidget);
    }

    // Enter email and tap Send code.
    await tester.enterText(find.byType(TextField).first, 'adam@arcana.app');
    await tester.pump();
    await tester.tap(find.text('Send code'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();

    expect(sendCount, 1);
    expect(find.text('6-digit verification code sent to adam@arcana.app.'), findsOneWidget);
    expect(find.text('Resend in 00:30'), findsOneWidget);

    // Advance 30s so Resend code button becomes clickable, then resend.
    await tester.pump(const Duration(seconds: 31));
    await tester.tap(find.text('Resend code'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    expect(sendCount, 2);

    // Paste 6-digit code directly into box 0 -> distributes into boxes 0..5.
    await tester.enterText(find.byKey(const ValueKey<String>('otp_box_0')), '739204');
    await tester.pump();

    await tester.tap(find.text('Verify email  →'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    expect(verifiedEmail, 'adam@arcana.app');

    // Clear cooldown timer cleanly and verify unconfigured 503 + Skip flow.
    await tester.pump(const Duration(seconds: 31));
    unconfigured = true;
    verifiedEmail = null;
    await tester.tap(find.text('Send code'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    expect(
      find.textContaining('Email delivery is not configured'),
      findsOneWidget,
    );

    await tester.tap(
      find.text('Skip email verification (local/personal vault)'),
    );
    expect(verifiedEmail, 'adam@arcana.app');
  });
}
