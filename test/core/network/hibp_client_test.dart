import 'package:arcana/core/network/hibp_client.dart';
import 'package:arcana/core/storage/vault_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  LoginItem makeLogin(String id, String password) {
    final now = DateTime.utc(2026, 1, 1);
    return LoginItem(
      id: id,
      name: 'Account $id',
      createdAt: now,
      updatedAt: now,
      username: 'user@example.com',
      password: password,
    );
  }

  group('HibpClient k-anonymity range checks', () {
    test('sends strictly 5-char SHA-1 prefix + Add-Padding and deduplicates', () async {
      final requestedPaths = <String>[];
      final headersSeen = <Map<String, String>>[];

      // SHA-1("password") == 5BAA61E4C9B93F3F0682250B6CF8331B7EE68FD8
      // Prefix: 5BAA6, Suffix: 1E4C9B93F3F0682250B6CF8331B7EE68FD8
      final mockHttp = MockClient((request) async {
        requestedPaths.add(request.url.path);
        headersSeen.add(request.headers);

        expect(request.url.host, 'api.pwnedpasswords.com');
        expect(request.headers['Add-Padding'], 'true');
        expect(request.url.path, isNot(contains('password')));
        expect(
          request.url.toString(),
          isNot(contains('1E4C9B93F3F0682250B6CF8331B7EE68FD8')),
        );

        final prefix = request.url.pathSegments.last;
        expect(prefix, matches(RegExp(r'^[A-F0-9]{5}$')));

        if (prefix == '5BAA6') {
          return http.Response(
            '000111222333444555666777888999AAAAB:0\r\n'
            '1E4C9B93F3F0682250B6CF8331B7EE68FD8:3861493\r\n',
            200,
          );
        }
        return http.Response('AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA:0\r\n', 200);
      });

      final client = HibpClient(httpClient: mockHttp);
      final report = await client.checkLogins([
        makeLogin('login-1', 'password'),
        makeLogin('login-2', 'password'),
        makeLogin('login-3', 'Arcana!UltraStrongUnique#2026'),
      ]);

      expect(requestedPaths.length, 2);
      expect(requestedPaths, contains('/range/5BAA6'));
      expect(report.totalLoginsChecked, 3);
      expect(report.compromisedCount, 2);
      expect(report.breachCountByLoginId['login-1'], 3861493);
      expect(report.breachCountByLoginId['login-2'], 3861493);
      expect(report.breachCountByLoginId['login-3'], 0);
      client.dispose();
    });

    test('throws HttpExceptionWithStatus on non-200 response', () async {
      final mockHttp = MockClient((_) async => http.Response('Busy', 503));
      final client = HibpClient(httpClient: mockHttp);

      expect(
        () => client.checkLogins([makeLogin('l1', 'password')]),
        throwsA(isA<HttpExceptionWithStatus>()),
      );
      client.dispose();
    });
  });
}
