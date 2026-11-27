import 'dart:convert';
import 'dart:io';

import 'package:arcana/app/app.dart';
import 'package:arcana/app/vault_controller.dart';
import 'package:arcana/core/network/api_client.dart';
import 'package:arcana/core/storage/vault_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final class _FakeCloudBackend {
  final Map<String, Map<String, dynamic>> usersByEmail = {};
  final Map<String, List<Map<String, dynamic>>> devicesByUser = {};
  final Map<String, Map<String, dynamic>> itemsById = {};
  int clock = 5000;

  http.Client createClient() {
    return MockClient((request) async {
      final path = request.url.path;
      final method = request.method;

      if (path == '/v1/auth/register' && method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final email = (body['email'] as String).toLowerCase();
        final userId = (body['user_id'] as String?) ?? 'cloud-user-1';
        final deviceId = 'device-${(devicesByUser[userId]?.length ?? 0) + 1}';
        usersByEmail[email] = {
          'user_id': userId,
          'email': email,
          'auth_verifier': body['auth_verifier'],
          'kdf_salt': body['kdf_salt'],
          'kdf_params': body['kdf_params'],
          'encrypted_vault_key': body['encrypted_vault_key'],
          'recovery_encrypted_vault_key': body['recovery_encrypted_vault_key'],
          'key_version': 1,
        };
        (devicesByUser[userId] ??= []).add({
          'id': deviceId,
          'device_name': body['device_name'],
          'platform': body['platform'],
          'last_seen_at': clock,
          'created_at': clock,
          'is_current': true,
        });
        return http.Response(
          jsonEncode({
            'user_id': userId,
            'device_id': deviceId,
            'access_token': 'jwt-$deviceId',
            'refresh_token': 'ref-$deviceId',
            'key_version': 1,
            'devices_count': 1,
          }),
          201,
        );
      }

      if (path == '/v1/auth/kdf-params' && method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final email = (body['email'] as String).toLowerCase();
        final user = usersByEmail[email];
        if (user == null) {
          return http.Response(
            jsonEncode({
              'error': {'code': 'USER_NOT_FOUND', 'message': 'Not found'}
            }),
            404,
          );
        }
        return http.Response(
          jsonEncode({
            'user_id': user['user_id'],
            'kdf_salt': user['kdf_salt'],
            'kdf_params': user['kdf_params'],
            'key_version': user['key_version'],
          }),
          200,
        );
      }

      if (path == '/v1/auth/login' && method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final email = (body['email'] as String).toLowerCase();
        final user = usersByEmail[email];
        if (user == null || user['auth_verifier'] != body['auth_verifier']) {
          return http.Response(
            jsonEncode({
              'error': {'code': 'INVALID_CREDENTIALS', 'message': 'Invalid'}
            }),
            401,
          );
        }
        final userId = user['user_id'] as String;
        final list = devicesByUser[userId] ??= [];
        final deviceId = 'device-${list.length + 1}';
        list.add({
          'id': deviceId,
          'device_name': body['device_name'],
          'platform': body['platform'],
          'last_seen_at': clock,
          'created_at': clock,
          'is_current': true,
        });
        return http.Response(
          jsonEncode({
            'user_id': userId,
            'device_id': deviceId,
            'is_new_device': true,
            'devices_count': list.length,
            'access_token': 'jwt-$deviceId',
            'refresh_token': 'ref-$deviceId',
            'kdf_salt': user['kdf_salt'],
            'kdf_params': user['kdf_params'],
            'encrypted_vault_key': user['encrypted_vault_key'],
            'recovery_encrypted_vault_key': user['recovery_encrypted_vault_key'],
            'key_version': user['key_version'],
          }),
          200,
        );
      }

      if (path == '/v1/sync/push' && method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final incoming = (body['items'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        final applied = <Map<String, dynamic>>[];
        for (final entry in incoming) {
          clock += 5;
          final id = entry['id'] as String;
          final nextVer = (entry['base_version'] as int) + 1;
          itemsById[id] = {
            'id': id,
            'item_kind': entry['item_kind'],
            'ciphertext': entry['ciphertext'],
            'nonce': entry['nonce'],
            'version': nextVer,
            'deleted': entry['deleted'],
            'updated_at': clock,
            'created_at': clock,
          };
          applied.add({'id': id, 'version': nextVer, 'updated_at': clock});
        }
        return http.Response(
          jsonEncode({
            'applied': applied,
            'conflicts': const <Map<String, dynamic>>[],
            'server_time': clock,
          }),
          200,
        );
      }

      if (path == '/v1/sync' && method == 'GET') {
        final since = int.parse(request.url.queryParameters['since'] ?? '0');
        final items = itemsById.values
            .where((e) => (e['updated_at'] as int) > since)
            .toList();
        return http.Response(
          jsonEncode({'items': items, 'has_more': false, 'server_time': clock}),
          200,
        );
      }

      if (path == '/v1/devices' && method == 'GET') {
        final allDevices = devicesByUser.values.expand((e) => e).toList();
        return http.Response(
          jsonEncode({'devices': allDevices}),
          200,
        );
      }

      return http.Response('{}', 404);
    });
  }
}

void main() {
  testWidgets(
      'Links cloud sync from Device 1, bootstraps Device 2 via AuthScreen, and syncs encrypted items',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 917));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final dir1 = Directory.systemTemp.createTempSync('arcana_dev1_');
    final dir2 = Directory.systemTemp.createTempSync('arcana_dev2_');
    addTearDown(() {
      dir1.deleteSync(recursive: true);
      dir2.deleteSync(recursive: true);
    });

    final cloud = _FakeCloudBackend();
    final api1 = SyncApiClient(httpClient: cloud.createClient());
    final api2 = SyncApiClient(httpClient: cloud.createClient());

    final dev1 = VaultController.forTesting(
      storageDirPath: dir1.path,
      apiClient: api1,
    );
    await tester.runAsync(() async {
      await dev1.initialize(skipSplashDelay: true);
      await dev1.createVault(
        fullName: 'Adam James',
        email: 'adam.james@email.com',
        masterPassword: 'ArcanaStrong!2026',
      );
      final now = DateTime.now().toUtc();
      await dev1.saveItem(
        LoginItem(
          id: 'cloud-login-1',
          name: 'Figma Cloud',
          createdAt: now,
          updatedAt: now,
          username: 'adam.james@email.com',
          password: 'Synced!Password#2026',
        ),
        isNew: true,
      );
      final linked = await dev1.linkCloudAccount(
        masterPassword: 'ArcanaStrong!2026',
        baseUrl: 'https://arcana-sync.test',
        deviceName: 'MacBook Pro',
      );
      expect(linked, isTrue);
    });

    expect(dev1.isCloudLinked, isTrue);
    expect(dev1.syncState, VaultSyncState.synced);
    expect(dev1.pendingSyncCount, 0);

    // Mount Device 1 Overview and verify live sync status copy
    await tester.pumpWidget(ArcanaApp(controller: dev1, skipSplashDelay: true));
    await tester.pumpAndSettle();
    expect(find.textContaining('All changes synced'), findsOneWidget);

    // Device 2 (fresh vault dir) signs in on AuthScreen -> pulls encrypted vault!
    final dev2 = VaultController.forTesting(
      storageDirPath: dir2.path,
      apiClient: api2,
    );
    await tester.pumpWidget(
      ArcanaApp(
        key: const ValueKey('device2'),
        controller: dev2,
        skipSplashDelay: true,
      ),
    );
    await tester.pumpAndSettle();

    // Tap "Already have a vault? Sign in" from 02 · Onboarding to enter AuthScreen
    await tester.tap(find.text('Already have a vault? Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to Arcana'), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'adam.james@email.com');
    await tester.enterText(fields.at(1), 'ArcanaStrong!2026');
    await tester.tap(find.text('Sign in & sync vault  →'));
    for (var i = 0;
        i < 200 && (dev2.isBusy || dev2.syncState == VaultSyncState.syncing);
        i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pumpAndSettle();

    expect(dev2.lastError, isNull);
    expect(dev2.stage, VaultAuthStage.unlocked);
    expect(dev2.items.any((i) => i.name == 'Figma Cloud'), isTrue);
    expect(
      dev2.notifications.any((n) => n.title == 'New device signed in'),
      isTrue,
    );

    dev1.dispose();
    dev2.dispose();
  });
}
