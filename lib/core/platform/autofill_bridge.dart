import 'package:flutter/services.dart';

import '../storage/vault_models.dart';

/// Minimal credential payload synced into native hardware-protected OS Autofill
/// storage (`AndroidKeyStore` / macOS App Group Keychain + `ASCredentialIdentityStore`).
final class AutofillEntry {
  const AutofillEntry({
    required this.id,
    required this.title,
    required this.domains,
    required this.androidPackages,
    required this.username,
    required this.password,
    this.totpSecret,
  });

  factory AutofillEntry.fromLogin(LoginItem login) {
    final domains = <String>{};
    final packages = <String>{};

    for (final rawUrl in login.urls) {
      final trimmed = rawUrl.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.toLowerCase().startsWith('androidapp://')) {
        final pkg = trimmed.substring('androidapp://'.length).trim();
        if (pkg.isNotEmpty) packages.add(pkg);
      } else {
        final host = normalizeDomain(trimmed);
        if (host != null) domains.add(host);
      }
    }

    for (final field in login.customFields) {
      final key = field.name.trim().toLowerCase();
      final val = field.value.trim();
      if (val.isEmpty) continue;
      if (key == 'android_package' ||
          key == 'package' ||
          key == 'packagename' ||
          key == 'package_name') {
        packages.add(val);
      }
    }

    return AutofillEntry(
      id: login.id,
      title: login.name,
      domains: domains.toList(growable: false),
      androidPackages: packages.toList(growable: false),
      username: login.username,
      password: login.password,
      totpSecret: login.totpSecret,
    );
  }

  final String id;
  final String title;
  final List<String> domains;
  final List<String> androidPackages;
  final String username;
  final String password;
  final String? totpSecret;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'domains': domains,
        'androidPackages': androidPackages,
        'username': username,
        'password': password,
        if (totpSecret != null && totpSecret!.isNotEmpty)
          'totpSecret': totpSecret,
      };

  /// Normalizes a user-supplied URL or domain string into a clean host.
  static String? normalizeDomain(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;
    final withScheme = trimmed.contains('://') ? trimmed : 'https://$trimmed';
    final uri = Uri.tryParse(withScheme);
    final host = uri?.host.toLowerCase().trim();
    if (host == null || host.isEmpty) return null;
    return host.startsWith('www.') ? host.substring(4) : host;
  }
}

/// Credential captured by Android `AutofillService.onSaveRequest` and staged in
/// hardware-encrypted native storage until imported into SQLCipher.
final class PendingAutofillSave {
  const PendingAutofillSave({
    required this.title,
    required this.username,
    required this.password,
    this.url,
    this.packageName,
  });

  factory PendingAutofillSave.fromJson(Map<Object?, Object?> map) {
    return PendingAutofillSave(
      title: (map['title'] as String?)?.trim() ?? 'Saved Login',
      username: (map['username'] as String?) ?? '',
      password: (map['password'] as String?) ?? '',
      url: map['url'] as String?,
      packageName: map['packageName'] as String?,
    );
  }

  final String title;
  final String username;
  final String password;
  final String? url;
  final String? packageName;
}

/// Platform MethodChannel bridge (`com.arcana/autofill`) syncing encrypted local
/// login indices to Android `AutofillService` and macOS `ASCredentialProviderViewController`.
final class AutofillBridge {
  AutofillBridge({MethodChannel? channel})
      : _channel = channel ?? defaultChannel;

  static const String channelName = 'com.arcana/autofill';
  static const MethodChannel defaultChannel = MethodChannel(channelName);

  final MethodChannel _channel;

  Future<bool> isAutofillEnabledBySystem() async {
    try {
      final enabled = await _channel.invokeMethod<bool>(
        'isAutofillEnabledBySystem',
      );
      return enabled ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> openSystemAutofillSettings() async {
    try {
      final opened = await _channel.invokeMethod<bool>(
        'openSystemAutofillSettings',
      );
      return opened ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> syncAutofillIndex(List<AutofillEntry> entries) async {
    try {
      await _channel.invokeMethod<void>(
        'syncAutofillIndex',
        <String, Object?>{
          'entries': entries.map((e) => e.toJson()).toList(growable: false),
        },
      );
    } on MissingPluginException {
      // Unsupported desktop/headless test hosts treat autofill sync as no-op.
    }
  }

  Future<void> clearAutofillIndex() async {
    try {
      await _channel.invokeMethod<void>('clearAutofillIndex');
    } on MissingPluginException {
      // No-op when running on hosts without native autofill plugin.
    }
  }

  Future<List<PendingAutofillSave>> consumePendingSaves() async {
    try {
      final rawList = await _channel.invokeMethod<List<Object?>>(
        'consumePendingSaves',
      );
      if (rawList == null || rawList.isEmpty) {
        return const <PendingAutofillSave>[];
      }
      return rawList
          .whereType<Map<Object?, Object?>>()
          .map(PendingAutofillSave.fromJson)
          .where((s) => s.username.isNotEmpty || s.password.isNotEmpty)
          .toList(growable: false);
    } on MissingPluginException {
      return const <PendingAutofillSave>[];
    } on PlatformException {
      return const <PendingAutofillSave>[];
    }
  }
}
