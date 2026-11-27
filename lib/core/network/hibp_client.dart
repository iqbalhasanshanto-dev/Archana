import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../storage/vault_models.dart';

/// Result of an on-demand k-anonymity password breach check.
final class HibpBreachReport {
  const HibpBreachReport({
    required this.checkedAt,
    required this.totalLoginsChecked,
    required this.breachCountByLoginId,
  });

  final DateTime checkedAt;
  final int totalLoginsChecked;
  final Map<String, int> breachCountByLoginId;

  int get compromisedCount =>
      breachCountByLoginId.values.where((count) => count > 0).length;
}

/// Have I Been Pwned k-anonymity client (`https://api.pwnedpasswords.com/range`).
///
/// Strictly hashes passwords locally with SHA-1 and sends ONLY the first 5
/// uppercase hex characters over HTTPS (`Add-Padding: true`). Never sends
/// full SHA-1 hashes or plaintext passwords.
final class HibpClient {
  HibpClient({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 12),
  })  : _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null;

  static const String _rangeBaseUrl = 'https://api.pwnedpasswords.com/range';

  final http.Client _http;
  final bool _ownsHttp;
  final Duration timeout;

  /// Checks all [logins] with non-empty passwords using k-anonymity.
  Future<HibpBreachReport> checkLogins(
    List<LoginItem> logins, {
    void Function(int completedPrefixes, int totalPrefixes)? onProgress,
  }) async {
    final hashByLoginId = <String, String>{};
    final loginsByPrefix = <String, List<String>>{};

    for (final login in logins) {
      if (login.password.isEmpty) continue;
      final fullHash =
          sha1.convert(utf8.encode(login.password)).toString().toUpperCase();
      hashByLoginId[login.id] = fullHash;
      final prefix = fullHash.substring(0, 5);
      (loginsByPrefix[prefix] ??= <String>[]).add(login.id);
    }

    final prefixResponses = <String, Map<String, int>>{};
    final prefixes = loginsByPrefix.keys.toList();
    for (var i = 0; i < prefixes.length; i++) {
      final prefix = prefixes[i];
      prefixResponses[prefix] = await _fetchSuffixCountsForPrefix(prefix);
      onProgress?.call(i + 1, prefixes.length);
    }

    final results = <String, int>{};
    for (final entry in hashByLoginId.entries) {
      final fullHash = entry.value;
      final prefix = fullHash.substring(0, 5);
      final suffix = fullHash.substring(5);
      results[entry.key] = prefixResponses[prefix]?[suffix] ?? 0;
    }

    return HibpBreachReport(
      checkedAt: DateTime.now().toUtc(),
      totalLoginsChecked: hashByLoginId.length,
      breachCountByLoginId: results,
    );
  }

  Future<Map<String, int>> _fetchSuffixCountsForPrefix(String prefix) async {
    assert(prefix.length == 5, 'HIBP range API accepts strictly 5 hex chars.');
    final uri = Uri.parse('$_rangeBaseUrl/$prefix');
    final response = await _http.get(
      uri,
      headers: const <String, String>{
        'Add-Padding': 'true',
        'User-Agent': 'Arcana-ZeroKnowledge-Client/1.0',
      },
    ).timeout(timeout);

    if (response.statusCode != 200) {
      throw HttpExceptionWithStatus(
        statusCode: response.statusCode,
        message: 'HIBP range query failed with HTTP ${response.statusCode}.',
      );
    }

    final counts = <String, int>{};
    for (final line in LineSplitter.split(response.body)) {
      final parts = line.trim().split(':');
      if (parts.length != 2) continue;
      final suffix = parts[0].trim().toUpperCase();
      final count = int.tryParse(parts[1].trim()) ?? 0;
      if (suffix.isNotEmpty && count > 0) {
        counts[suffix] = count;
      }
    }
    return counts;
  }

  void dispose() {
    if (_ownsHttp) {
      _http.close();
    }
  }
}

final class HttpExceptionWithStatus implements Exception {
  const HttpExceptionWithStatus({
    required this.statusCode,
    required this.message,
  });

  final int statusCode;
  final String message;

  @override
  String toString() => message;
}
