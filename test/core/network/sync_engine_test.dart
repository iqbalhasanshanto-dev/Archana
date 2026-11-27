import 'dart:convert';
import 'dart:io';

import 'package:arcana/core/crypto/aead_cipher.dart';
import 'package:arcana/core/crypto/argon2id_kdf.dart';
import 'package:arcana/core/crypto/key_hierarchy.dart';
import 'package:arcana/core/network/api_client.dart';
import 'package:arcana/core/network/sync_engine.dart';
import 'package:arcana/core/storage/sqlcipher_db.dart';
import 'package:arcana/core/storage/vault_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

final class _FakeCloudStore {
  final Map<String, Map<String, dynamic>> items = {};
  int cursorClock = 1000;
  int refreshCalls = 0;
  String validAccessToken = 'access-1';
  String validRefreshToken = 'refresh-1';
  bool expireNextAccess = false;

  http.Client createClient() {
    return MockClient((request) async {
      if (request.url.path == '/v1/auth/refresh') {
        refreshCalls++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['refresh_token'] != validRefreshToken) {
          return http.Response(
            jsonEncode({
              'error': {'code': 'INVALID_REFRESH', 'message': 'Bad refresh'}
            }),
            401,
          );
        }
        validAccessToken = 'access-${refreshCalls + 1}';
        validRefreshToken = 'refresh-${refreshCalls + 1}';
        return http.Response(
          jsonEncode({
            'access_token': validAccessToken,
            'refresh_token': validRefreshToken,
          }),
          200,
        );
      }

      if (expireNextAccess) {
        expireNextAccess = false;
        return http.Response(
          jsonEncode({
            'error': {'code': 'INVALID_TOKEN', 'message': 'Expired'}
          }),
          401,
        );
      }

      final auth = request.headers['Authorization'];
      if (auth != 'Bearer $validAccessToken') {
        return http.Response(
          jsonEncode({
            'error': {'code': 'UNAUTHORIZED', 'message': 'Missing/bad token'}
          }),
          401,
        );
      }

      if (request.url.path == '/v1/sync' && request.method == 'GET') {
        final since =
            int.parse(request.url.queryParameters['since'] ?? '0');
        final matching = items.values
            .where((row) => (row['updated_at'] as int) > since)
            .toList()
          ..sort(
            (a, b) => (a['updated_at'] as int).compareTo(b['updated_at'] as int),
          );
        final lastTs = matching.isNotEmpty
            ? matching.last['updated_at'] as int
            : since;
        return http.Response(
          jsonEncode({
            'items': matching,
            'has_more': false,
            'server_time': lastTs,
          }),
          200,
        );
      }

      if (request.url.path == '/v1/sync/push' && request.method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final incoming = (body['items'] as List<dynamic>)
            .cast<Map<String, dynamic>>();

        final applied = <Map<String, dynamic>>[];
        final conflicts = <Map<String, dynamic>>[];

        for (final entry in incoming) {
          final id = entry['id'] as String;
          final baseVersion = entry['base_version'] as int;
          final existing = items[id];

          if (baseVersion == 0 && existing == null) {
            cursorClock += 10;
            items[id] = <String, dynamic>{
              'id': id,
              'item_kind': entry['item_kind'],
              'ciphertext': entry['ciphertext'],
              'nonce': entry['nonce'],
              'version': 1,
              'deleted': entry['deleted'],
              'updated_at': cursorClock,
              'created_at': cursorClock,
            };
            applied.add({'id': id, 'version': 1, 'updated_at': cursorClock});
          } else if (existing != null && existing['version'] == baseVersion) {
            cursorClock += 10;
            final nextVersion = baseVersion + 1;
            items[id] = <String, dynamic>{
              'id': id,
              'item_kind': entry['item_kind'],
              'ciphertext': entry['ciphertext'],
              'nonce': entry['nonce'],
              'version': nextVersion,
              'deleted': entry['deleted'],
              'updated_at': cursorClock,
              'created_at': existing['created_at'],
            };
            applied.add(
              {'id': id, 'version': nextVersion, 'updated_at': cursorClock},
            );
          } else if (existing != null) {
            conflicts.add({'id': id, 'server_item': existing});
          }
        }

        return http.Response(
          jsonEncode({
            'applied': applied,
            'conflicts': conflicts,
            'server_time': cursorClock,
          }),
          conflicts.isNotEmpty ? 409 : 200,
        );
      }

      return http.Response('{}', 404);
    });
  }
}

void main() {
  test(
      'SyncEngine pushes ciphertext only, pulls deltas across devices, refreshes on 401, and resolves 409 conflicts',
      () async {
    final tempDir = Directory.systemTemp.createTempSync('arcana_sync_engine_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final kdf = Argon2idKdf();
    final cipher = AeadCipher();
    final hierarchy = KeyHierarchy(kdf: kdf, cipher: cipher);
    final vaultKey = hierarchy.generateVaultKey();
    addTearDown(vaultKey.wipe);

    final dbA = VaultDatabase(
      dbPath: p.join(tempDir.path, 'mac.db'),
      cipher: cipher,
      keyHierarchy: hierarchy,
    );
    final dbB = VaultDatabase(
      dbPath: p.join(tempDir.path, 'android.db'),
      cipher: cipher,
      keyHierarchy: hierarchy,
    );
    await dbA.unlock(vaultKey);
    await dbB.unlock(vaultKey);
    addTearDown(() {
      dbA.lock();
      dbB.lock();
    });

    final cloud = _FakeCloudStore();
    final api = SyncApiClient(httpClient: cloud.createClient());
    final engine = SyncEngine(apiClient: api, cipher: cipher);

    var sessionA = const CloudSession(
      baseUrl: 'https://sync.arcana.test',
      userId: 'user-1',
      deviceId: 'device-mac',
      accessToken: 'access-1',
      refreshToken: 'refresh-1',
      keyVersion: 1,
    );
    const sessionB = CloudSession(
      baseUrl: 'https://sync.arcana.test',
      userId: 'user-1',
      deviceId: 'device-android',
      accessToken: 'access-1',
      refreshToken: 'refresh-1',
      keyVersion: 1,
    );

    // 1. Device A creates a folder & login with sensitive secrets
    final t0 = DateTime.utc(2026, 11, 27, 10, 0, 0);
    final folder = Folder(
      id: 'folder-1',
      name: 'Personal',
      createdAt: t0,
      updatedAt: t0,
    );
    final login = LoginItem(
      id: 'login-1',
      name: 'GitHub',
      folderId: 'folder-1',
      createdAt: t0,
      updatedAt: t0,
      username: 'adamjames',
      password: 'UltraSecret!Password#99',
      urls: const ['https://github.com'],
    );
    dbA.putFolder(folder);
    dbA.putItem(login);

    // Force an expired token once to test automatic 401 refresh + retry
    cloud.expireNextAccess = true;
    final res1 = await engine.synchronize(
      db: dbA,
      session: sessionA,
      onSessionRefreshed: (updated) async => sessionA = updated,
    );
    expect(res1.pushedCount, 2);
    expect(cloud.refreshCalls, 1);
    expect(sessionA.accessToken, 'access-2');
    expect(dbA.syncQueue.countPending(), 0);

    // Verify server JSON holds zero plaintext strings
    final wireDump = jsonEncode(cloud.items);
    expect(wireDump, isNot(contains('GitHub')));
    expect(wireDump, isNot(contains('UltraSecret')));
    expect(wireDump, isNot(contains('adamjames')));
    expect(wireDump, isNot(contains('Personal')));

    // 2. Device B pulls both records and decrypts them
    final activeSessionB = sessionB.copyWith(
      accessToken: sessionA.accessToken,
      refreshToken: sessionA.refreshToken,
    );
    final pullB = await engine.synchronize(db: dbB, session: activeSessionB);
    expect(pullB.pulledCount, 2);
    expect(dbB.getFolder('folder-1')?.name, 'Personal');
    final pulledLogin = dbB.getItem('login-1') as LoginItem?;
    expect(pulledLogin?.password, 'UltraSecret!Password#99');
    expect(pulledLogin?.syncVersion, 1);

    // 3. Concurrent edit conflict:
    // Device B edits first (t1) and pushes -> server reaches v2.
    // Device A edits stale v1 later (t2 > t1) and pushes -> triggers 409!
    final t1 = t0.add(const Duration(minutes: 1));
    final t2 = t0.add(const Duration(minutes: 2));
    dbB.putItem(
      LoginItem(
        id: pulledLogin!.id,
        name: pulledLogin.name,
        folderId: pulledLogin.folderId,
        createdAt: pulledLogin.createdAt,
        updatedAt: t1,
        syncVersion: pulledLogin.syncVersion,
        username: pulledLogin.username,
        password: 'AndroidPassword!2',
        urls: pulledLogin.urls,
      ),
    );
    await engine.synchronize(db: dbB, session: activeSessionB);
    expect((dbB.getItem('login-1') as LoginItem).syncVersion, 2);

    final staleLocal = dbA.getItem('login-1') as LoginItem;
    dbA.putItem(
      LoginItem(
        id: staleLocal.id,
        name: staleLocal.name,
        folderId: staleLocal.folderId,
        createdAt: staleLocal.createdAt,
        updatedAt: t2,
        syncVersion: staleLocal.syncVersion,
        username: staleLocal.username,
        password: 'MacNewerPassword!3',
        urls: staleLocal.urls,
      ),
    );

    final conflictRes = await engine.synchronize(db: dbA, session: sessionA);
    expect(conflictRes.conflictCount, 1);

    // Newer Mac password wins on login-1, and older Android edit is preserved as conflict copy!
    final allAfterConflict = dbA.listItems().cast<LoginItem>();
    expect(allAfterConflict, hasLength(2));
    final canonical = allAfterConflict.firstWhere((e) => e.id == 'login-1');
    final copy = allAfterConflict.firstWhere((e) => e.id != 'login-1');
    expect(canonical.password, 'MacNewerPassword!3');
    expect(copy.name, 'GitHub (conflict copy)');
    expect(copy.password, 'AndroidPassword!2');

    // Sync Device B -> converges to exact same 2 items without errors
    await engine.synchronize(db: dbB, session: activeSessionB);
    expect((dbB.getItem('login-1') as LoginItem).password, 'MacNewerPassword!3');
    expect(dbB.listItems(), hasLength(2));

    // 4. Tombstone delete on A propagates to B
    dbA.deleteItem(copy.id);
    await engine.synchronize(db: dbA, session: sessionA);
    await engine.synchronize(db: dbB, session: activeSessionB);
    expect(dbB.getItem(copy.id), isNull);
    expect(dbB.listItems(), hasLength(1));
  });
}
