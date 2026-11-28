import 'dart:io';

import 'package:arcana/app/vault_controller.dart';
import 'package:arcana/core/platform/autofill_bridge.dart';
import 'package:arcana/core/storage/vault_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AutofillBridge & VaultController encrypted autofill sync', () {
    const channel = MethodChannel('com.arcana/autofill');
    final recordedCalls = <MethodCall>[];
    var systemEnabled = false;
    var pendingSaves = <Map<String, Object?>>[];

    setUp(() {
      recordedCalls.clear();
      systemEnabled = false;
      pendingSaves = <Map<String, Object?>>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        switch (call.method) {
          case 'isAutofillEnabledBySystem':
            return systemEnabled;
          case 'openSystemAutofillSettings':
            systemEnabled = true;
            return true;
          case 'syncAutofillIndex':
            return null;
          case 'clearAutofillIndex':
            return null;
          case 'consumePendingSaves':
            final out = List<Map<String, Object?>>.from(pendingSaves);
            pendingSaves.clear();
            return out;
        }
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('AutofillEntry extracts normalized domains, android packages, and TOTP',
        () {
      final now = DateTime.now().toUtc();
      final login = LoginItem(
        id: 'login-1',
        name: 'GitHub',
        createdAt: now,
        updatedAt: now,
        username: 'adam@arcana.dev',
        password: 'SuperSecret!Password99',
        urls: const [
          'https://www.github.com/login',
          'androidapp://com.github.android',
        ],
        totpSecret: 'JBSWY3DPEHPK3PXP',
        customFields: const [
          CustomField(
            id: 'cf-1',
            name: 'android_package',
            type: CustomFieldType.text,
            value: 'com.enterprise.github',
          ),
        ],
      );

      final entry = AutofillEntry.fromLogin(login);
      expect(entry.domains, ['github.com']);
      expect(
        entry.androidPackages,
        containsAll(['com.github.android', 'com.enterprise.github']),
      );
      expect(entry.totpSecret, 'JBSWY3DPEHPK3PXP');
    });

    test('VaultController syncs index on enable/save/delete/unlock and keeps disk zero-knowledge',
        () async {
      final tempDir = Directory.systemTemp.createTempSync('arcana_af_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final controller = VaultController.forTesting(
        storageDirPath: tempDir.path,
        autofillBridge: AutofillBridge(channel: channel),
      );
      addTearDown(controller.dispose);

      await controller.createVault(
        fullName: 'Adam James',
        email: 'adam.james@email.com',
        masterPassword: 'ArcanaMaster!Password2026',
      );

      final now = DateTime.now().toUtc();
      const secretPass = 'VeryUniqueSecret!#8842';
      final login = LoginItem(
        id: 'login-gh',
        name: 'GitHub Personal',
        createdAt: now,
        updatedAt: now,
        username: 'adamjames',
        password: secretPass,
        urls: const ['https://github.com'],
      );
      await controller.saveItem(login, isNew: true);

      // Autofill defaults to disabled -> no sync calls yet.
      expect(
        recordedCalls.where((c) => c.method == 'syncAutofillIndex'),
        isEmpty,
      );

      // Enable OS Autofill -> pushes encrypted index immediately.
      await controller.setAutofillEnabled(true);
      final syncCalls =
          recordedCalls.where((c) => c.method == 'syncAutofillIndex').toList();
      expect(syncCalls.length, 1);
      final payload =
          (syncCalls.last.arguments as Map<dynamic, dynamic>)['entries']
              as List<dynamic>;
      expect(payload.length, 1);
      expect((payload.first as Map<dynamic, dynamic>)['password'], secretPass);

      // Delete login -> updates index to 0 entries.
      await controller.deleteItem(login);
      final syncAfterDelete =
          recordedCalls.where((c) => c.method == 'syncAutofillIndex').last;
      expect(
        (syncAfterDelete.arguments as Map<dynamic, dynamic>)['entries'],
        isEmpty,
      );

      // Lock vault & verify zero plaintext secrets exist in metadata/prefs JSON files.
      controller.lockVault();
      expect(controller.items, isEmpty);

      final metaText =
          File(p.join(tempDir.path, 'vault_meta.json')).readAsStringSync();
      final prefsText =
          File(p.join(tempDir.path, 'vault_prefs.json')).readAsStringSync();
      expect(metaText, isNot(contains(secretPass)));
      expect(metaText, isNot(contains('ArcanaMaster!Password2026')));
      expect(prefsText, isNot(contains(secretPass)));

      // Simulate Android onSaveRequest staging a credential before unlock.
      pendingSaves.add(<String, Object?>{
        'title': 'example.org',
        'username': 'newuser@example.org',
        'password': 'StagedPassword!2026',
        'url': 'https://example.org',
      });

      final unlocked = await controller.unlockWithPassword(
        'ArcanaMaster!Password2026',
      );
      expect(unlocked, isTrue);
      expect(
        controller.items.whereType<LoginItem>().any(
              (l) =>
                  l.username == 'newuser@example.org' &&
                  l.password == 'StagedPassword!2026',
            ),
        isTrue,
      );

      // Disabling OS Autofill purges the native index.
      await controller.setAutofillEnabled(false);
      expect(
        recordedCalls.where((c) => c.method == 'clearAutofillIndex').length,
        1,
      );
    });
  });
}
