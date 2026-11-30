import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../crypto/aead_cipher.dart';
import '../crypto/argon2id_kdf.dart';
import '../storage/sync_queue.dart';

/// Persisted session credentials stored encrypted inside SQLCipher
/// `vault_metadata` while unlocked.
final class CloudSession {
  const CloudSession({
    required this.baseUrl,
    required this.userId,
    required this.deviceId,
    required this.accessToken,
    required this.refreshToken,
    required this.keyVersion,
  });

  factory CloudSession.fromJson(Map<String, dynamic> json) {
    return CloudSession(
      baseUrl: json['baseUrl'] as String,
      userId: json['userId'] as String,
      deviceId: json['deviceId'] as String,
      accessToken: json['accessToken'] as String,
      refreshToken: json['refreshToken'] as String,
      keyVersion: (json['keyVersion'] as num).toInt(),
    );
  }

  final String baseUrl;
  final String userId;
  final String deviceId;
  final String accessToken;
  final String refreshToken;
  final int keyVersion;

  CloudSession copyWith({
    String? baseUrl,
    String? accessToken,
    String? refreshToken,
    int? keyVersion,
  }) {
    return CloudSession(
      baseUrl: baseUrl ?? this.baseUrl,
      userId: userId,
      deviceId: deviceId,
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      keyVersion: keyVersion ?? this.keyVersion,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'accessToken': accessToken,
        'baseUrl': baseUrl,
        'deviceId': deviceId,
        'keyVersion': keyVersion,
        'refreshToken': refreshToken,
        'userId': userId,
      };
}

/// Structured HTTP/API error from the Cloudflare sync Worker.
final class ApiException implements Exception {
  const ApiException({
    required this.statusCode,
    required this.code,
    required this.message,
    this.isNetworkError = false,
  });

  final int statusCode;
  final String code;
  final String message;
  final bool isNetworkError;

  @override
  String toString() => 'ApiException($statusCode $code): $message';
}

final class SendOtpResult {
  const SendOtpResult({
    required this.sent,
    required this.delivery,
    required this.expiresInSeconds,
  });

  factory SendOtpResult.fromJson(Map<String, dynamic> json) {
    return SendOtpResult(
      sent: json['sent'] as bool? ?? false,
      delivery: (json['delivery'] as String?) ?? 'email',
      expiresInSeconds: (json['expires_in_seconds'] as num?)?.toInt() ?? 600,
    );
  }

  final bool sent;
  final String delivery;
  final int expiresInSeconds;
}

final class RemoteKdfParams {
  const RemoteKdfParams({
    required this.userId,
    required this.kdfSaltBase64,
    required this.kdfParams,
    required this.keyVersion,
  });

  factory RemoteKdfParams.fromJson(Map<String, dynamic> json) {
    return RemoteKdfParams(
      userId: json['user_id'] as String,
      kdfSaltBase64: json['kdf_salt'] as String,
      kdfParams:
          Argon2idParams.fromJson(json['kdf_params'] as Map<String, dynamic>),
      keyVersion: (json['key_version'] as num).toInt(),
    );
  }

  final String userId;
  final String kdfSaltBase64;
  final Argon2idParams kdfParams;
  final int keyVersion;
}

final class RemoteAuthResult {
  const RemoteAuthResult({
    required this.userId,
    required this.deviceId,
    required this.accessToken,
    required this.refreshToken,
    required this.keyVersion,
    required this.devicesCount,
    this.isNewDevice = false,
    this.kdfSaltBase64,
    this.kdfParams,
    this.encryptedVaultKey,
    this.recoveryEncryptedVaultKey,
  });

  factory RemoteAuthResult.fromJson(Map<String, dynamic> json) {
    return RemoteAuthResult(
      userId: json['user_id'] as String,
      deviceId: json['device_id'] as String,
      accessToken: json['access_token'] as String,
      refreshToken: json['refresh_token'] as String,
      keyVersion: (json['key_version'] as num).toInt(),
      devicesCount: (json['devices_count'] as num?)?.toInt() ?? 1,
      isNewDevice: json['is_new_device'] as bool? ?? false,
      kdfSaltBase64: json['kdf_salt'] as String?,
      kdfParams: json['kdf_params'] != null
          ? Argon2idParams.fromJson(json['kdf_params'] as Map<String, dynamic>)
          : null,
      encryptedVaultKey: json['encrypted_vault_key'] != null
          ? EncryptedPayload.fromBase64Json(
              json['encrypted_vault_key'] as Map<String, dynamic>,
            )
          : null,
      recoveryEncryptedVaultKey: json['recovery_encrypted_vault_key'] != null
          ? EncryptedPayload.fromBase64Json(
              json['recovery_encrypted_vault_key'] as Map<String, dynamic>,
            )
          : null,
    );
  }

  final String userId;
  final String deviceId;
  final String accessToken;
  final String refreshToken;
  final int keyVersion;
  final int devicesCount;
  final bool isNewDevice;
  final String? kdfSaltBase64;
  final Argon2idParams? kdfParams;
  final EncryptedPayload? encryptedVaultKey;
  final EncryptedPayload? recoveryEncryptedVaultKey;
}

final class RemoteDevice {
  const RemoteDevice({
    required this.id,
    required this.deviceName,
    required this.platform,
    required this.lastSeenAt,
    required this.createdAt,
    required this.isCurrent,
  });

  factory RemoteDevice.fromJson(Map<String, dynamic> json) {
    return RemoteDevice(
      id: json['id'] as String,
      deviceName: json['device_name'] as String,
      platform: json['platform'] as String,
      lastSeenAt: DateTime.fromMillisecondsSinceEpoch(
        (json['last_seen_at'] as num).toInt(),
        isUtc: true,
      ),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (json['created_at'] as num).toInt(),
        isUtc: true,
      ),
      isCurrent: json['is_current'] as bool? ?? false,
    );
  }

  final String id;
  final String deviceName;
  final String platform;
  final DateTime lastSeenAt;
  final DateTime createdAt;
  final bool isCurrent;
}

final class RemoteEncryptedItem {
  const RemoteEncryptedItem({
    required this.id,
    required this.itemKind,
    required this.ciphertextBase64,
    required this.nonceBase64,
    required this.version,
    required this.deleted,
    required this.updatedAt,
    required this.createdAt,
  });

  factory RemoteEncryptedItem.fromJson(Map<String, dynamic> json) {
    return RemoteEncryptedItem(
      id: json['id'] as String,
      itemKind: SyncEntityKind.fromWire(json['item_kind'] as String),
      ciphertextBase64: json['ciphertext'] as String,
      nonceBase64: json['nonce'] as String,
      version: (json['version'] as num).toInt(),
      deleted: json['deleted'] as bool,
      updatedAt: (json['updated_at'] as num).toInt(),
      createdAt: (json['created_at'] as num).toInt(),
    );
  }

  final String id;
  final SyncEntityKind itemKind;
  final String ciphertextBase64;
  final String nonceBase64;
  final int version;
  final bool deleted;
  final int updatedAt;
  final int createdAt;

  EncryptedPayload toEncryptedPayload() => EncryptedPayload(
        ciphertext: base64Decode(ciphertextBase64),
        nonce: base64Decode(nonceBase64),
      );
}

final class SyncPullResponse {
  const SyncPullResponse({
    required this.items,
    required this.hasMore,
    required this.serverTime,
  });

  factory SyncPullResponse.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>;
    return SyncPullResponse(
      items: rawItems
          .map((e) => RemoteEncryptedItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      hasMore: json['has_more'] as bool? ?? false,
      serverTime: (json['server_time'] as num).toInt(),
    );
  }

  final List<RemoteEncryptedItem> items;
  final bool hasMore;
  final int serverTime;
}

final class SyncPushItem {
  const SyncPushItem({
    required this.id,
    required this.itemKind,
    required this.payload,
    required this.baseVersion,
    required this.deleted,
  });

  final String id;
  final SyncEntityKind itemKind;
  final EncryptedPayload payload;
  final int baseVersion;
  final bool deleted;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'base_version': baseVersion,
        'ciphertext': base64Encode(payload.ciphertext),
        'deleted': deleted,
        'id': id,
        'item_kind': itemKind.wireValue,
        'nonce': base64Encode(payload.nonce),
      };
}

final class SyncPushApplied {
  const SyncPushApplied({
    required this.id,
    required this.version,
    required this.updatedAt,
  });

  factory SyncPushApplied.fromJson(Map<String, dynamic> json) {
    return SyncPushApplied(
      id: json['id'] as String,
      version: (json['version'] as num).toInt(),
      updatedAt: (json['updated_at'] as num).toInt(),
    );
  }

  final String id;
  final int version;
  final int updatedAt;
}

final class SyncPushConflict {
  const SyncPushConflict({
    required this.id,
    required this.serverItem,
  });

  factory SyncPushConflict.fromJson(Map<String, dynamic> json) {
    return SyncPushConflict(
      id: json['id'] as String,
      serverItem: RemoteEncryptedItem.fromJson(
        json['server_item'] as Map<String, dynamic>,
      ),
    );
  }

  final String id;
  final RemoteEncryptedItem serverItem;
}

final class SyncPushResponse {
  const SyncPushResponse({
    required this.applied,
    required this.conflicts,
    required this.serverTime,
  });

  factory SyncPushResponse.fromJson(Map<String, dynamic> json) {
    final rawApplied = json['applied'] as List<dynamic>? ?? const <dynamic>[];
    final rawConflicts =
        json['conflicts'] as List<dynamic>? ?? const <dynamic>[];
    return SyncPushResponse(
      applied: rawApplied
          .map((e) => SyncPushApplied.fromJson(e as Map<String, dynamic>))
          .toList(),
      conflicts: rawConflicts
          .map((e) => SyncPushConflict.fromJson(e as Map<String, dynamic>))
          .toList(),
      serverTime: (json['server_time'] as num).toInt(),
    );
  }

  final List<SyncPushApplied> applied;
  final List<SyncPushConflict> conflicts;
  final int serverTime;
}

/// HTTP client communicating strictly with zero-knowledge ciphertext and
/// verifier payloads against the Cloudflare Workers + D1 API.
final class SyncApiClient {
  SyncApiClient({
    http.Client? httpClient,
    Duration requestTimeout = const Duration(seconds: 15),
  })  : _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null,
        _timeout = requestTimeout;

  static const String defaultBaseUrl = 'http://127.0.0.1:8787';

  final http.Client _http;
  final bool _ownsHttp;
  final Duration _timeout;
  Future<CloudSession?>? _refreshInFlight;

  Future<RemoteAuthResult> register({
    required String baseUrl,
    String? userId,
    required String email,
    required String authVerifierBase64,
    required String kdfSaltBase64,
    required Argon2idParams kdfParams,
    required EncryptedPayload encryptedVaultKey,
    required EncryptedPayload recoveryEncryptedVaultKey,
    required String deviceName,
    required String platform,
  }) async {
    final res = await _postJson(
      baseUrl: baseUrl,
      path: '/v1/auth/register',
      body: <String, dynamic>{
        'auth_verifier': authVerifierBase64,
        'device_name': deviceName,
        'email': email.trim().toLowerCase(),
        'encrypted_vault_key': encryptedVaultKey.toBase64Json(),
        'kdf_params': kdfParams.toJson(),
        'kdf_salt': kdfSaltBase64,
        'platform': platform,
        'recovery_encrypted_vault_key':
            recoveryEncryptedVaultKey.toBase64Json(),
        'user_id': ?userId,
      },
    );
    return RemoteAuthResult.fromJson(res);
  }

  Future<SendOtpResult> sendOtp({
    required String baseUrl,
    required String email,
  }) async {
    final res = await _postJson(
      baseUrl: baseUrl,
      path: '/v1/auth/send-otp',
      body: <String, dynamic>{'email': email.trim().toLowerCase()},
    );
    return SendOtpResult.fromJson(res);
  }

  Future<bool> verifyOtp({
    required String baseUrl,
    required String email,
    required String code,
  }) async {
    final res = await _postJson(
      baseUrl: baseUrl,
      path: '/v1/auth/verify-otp',
      body: <String, dynamic>{
        'code': code.trim(),
        'email': email.trim().toLowerCase(),
      },
    );
    return res['verified'] as bool? ?? false;
  }

  Future<RemoteKdfParams> fetchKdfParams({
    required String baseUrl,
    required String email,
  }) async {
    final res = await _postJson(
      baseUrl: baseUrl,
      path: '/v1/auth/kdf-params',
      body: <String, dynamic>{'email': email.trim().toLowerCase()},
    );
    return RemoteKdfParams.fromJson(res);
  }

  Future<RemoteAuthResult> login({
    required String baseUrl,
    required String email,
    required String authVerifierBase64,
    String? deviceId,
    required String deviceName,
    required String platform,
  }) async {
    final res = await _postJson(
      baseUrl: baseUrl,
      path: '/v1/auth/login',
      body: <String, dynamic>{
        'auth_verifier': authVerifierBase64,
        'device_id': ?deviceId,
        'device_name': deviceName,
        'email': email.trim().toLowerCase(),
        'platform': platform,
      },
    );
    return RemoteAuthResult.fromJson(res);
  }

  Future<SyncPullResponse> pullDelta({
    required CloudSession session,
    required int sinceCursor,
    int limit = 100,
    Future<void> Function(CloudSession updated)? onSessionRefreshed,
  }) async {
    final res = await _authenticatedRequest(
      session: session,
      method: 'GET',
      path: '/v1/sync?since=$sinceCursor&limit=$limit',
      onSessionRefreshed: onSessionRefreshed,
    );
    return SyncPullResponse.fromJson(res);
  }

  Future<SyncPushResponse> pushBatch({
    required CloudSession session,
    required List<SyncPushItem> items,
    Future<void> Function(CloudSession updated)? onSessionRefreshed,
  }) async {
    final res = await _authenticatedRequest(
      session: session,
      method: 'POST',
      path: '/v1/sync/push',
      body: <String, dynamic>{
        'items': items.map((e) => e.toJson()).toList(),
      },
      allowConflict409Json: true,
      onSessionRefreshed: onSessionRefreshed,
    );
    return SyncPushResponse.fromJson(res);
  }

  Future<List<RemoteDevice>> listDevices({
    required CloudSession session,
    Future<void> Function(CloudSession updated)? onSessionRefreshed,
  }) async {
    final res = await _authenticatedRequest(
      session: session,
      method: 'GET',
      path: '/v1/devices',
      onSessionRefreshed: onSessionRefreshed,
    );
    final raw = res['devices'] as List<dynamic>;
    return raw
        .map((e) => RemoteDevice.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> revokeDevice({
    required CloudSession session,
    required String deviceId,
    Future<void> Function(CloudSession updated)? onSessionRefreshed,
  }) async {
    await _authenticatedRequest(
      session: session,
      method: 'DELETE',
      path: '/v1/devices/$deviceId',
      onSessionRefreshed: onSessionRefreshed,
    );
  }

  Future<void> updateKeyEnvelope({
    required CloudSession session,
    required EncryptedPayload encryptedVaultKey,
    EncryptedPayload? recoveryEncryptedVaultKey,
    String? kdfSaltBase64,
    Argon2idParams? kdfParams,
    String? authVerifierBase64,
    required int keyVersion,
    Future<void> Function(CloudSession updated)? onSessionRefreshed,
  }) async {
    await _authenticatedRequest(
      session: session,
      method: 'PUT',
      path: '/v1/vault/key-envelope',
      body: <String, dynamic>{
        'auth_verifier': ?authVerifierBase64,
        'encrypted_vault_key': encryptedVaultKey.toBase64Json(),
        if (kdfParams != null) 'kdf_params': kdfParams.toJson(),
        'kdf_salt': ?kdfSaltBase64,
        'key_version': keyVersion,
        if (recoveryEncryptedVaultKey != null)
          'recovery_encrypted_vault_key':
              recoveryEncryptedVaultKey.toBase64Json(),
      },
      onSessionRefreshed: onSessionRefreshed,
    );
  }

  Future<Map<String, dynamic>> _authenticatedRequest({
    required CloudSession session,
    required String method,
    required String path,
    Map<String, dynamic>? body,
    bool allowConflict409Json = false,
    Future<void> Function(CloudSession updated)? onSessionRefreshed,
  }) async {
    try {
      return await _executeRequest(
        baseUrl: session.baseUrl,
        method: method,
        path: path,
        bearerToken: session.accessToken,
        body: body,
        allowConflict409Json: allowConflict409Json,
      );
    } on ApiException catch (e) {
      if (e.statusCode != 401) rethrow;
      final refreshed = await _refreshSingleFlight(session, onSessionRefreshed);
      if (refreshed == null) rethrow;
      return _executeRequest(
        baseUrl: refreshed.baseUrl,
        method: method,
        path: path,
        bearerToken: refreshed.accessToken,
        body: body,
        allowConflict409Json: allowConflict409Json,
      );
    }
  }

  Future<CloudSession?> _refreshSingleFlight(
    CloudSession session,
    Future<void> Function(CloudSession updated)? onSessionRefreshed,
  ) async {
    final existing = _refreshInFlight;
    if (existing != null) return existing;

    final completer = Completer<CloudSession?>();
    _refreshInFlight = completer.future;
    try {
      final res = await _postJson(
        baseUrl: session.baseUrl,
        path: '/v1/auth/refresh',
        body: <String, dynamic>{
          'device_id': session.deviceId,
          'refresh_token': session.refreshToken,
        },
      );
      final updated = session.copyWith(
        accessToken: res['access_token'] as String,
        refreshToken: res['refresh_token'] as String,
      );
      if (onSessionRefreshed != null) {
        await onSessionRefreshed(updated);
      }
      completer.complete(updated);
      return updated;
    } catch (_) {
      completer.complete(null);
      return null;
    } finally {
      _refreshInFlight = null;
    }
  }

  Future<Map<String, dynamic>> _postJson({
    required String baseUrl,
    required String path,
    required Map<String, dynamic> body,
  }) {
    return _executeRequest(
      baseUrl: baseUrl,
      method: 'POST',
      path: path,
      body: body,
    );
  }

  Future<Map<String, dynamic>> _executeRequest({
    required String baseUrl,
    required String method,
    required String path,
    String? bearerToken,
    Map<String, dynamic>? body,
    bool allowConflict409Json = false,
  }) async {
    final normalizedBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final uri = Uri.parse('$normalizedBase$path');
    final headers = <String, String>{
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
      if (bearerToken != null) 'Authorization': 'Bearer $bearerToken',
    };

    http.Response response;
    try {
      final encodedBody = body != null ? jsonEncode(body) : null;
      response = switch (method) {
        'GET' => await _http.get(uri, headers: headers).timeout(_timeout),
        'POST' => await _http
            .post(uri, headers: headers, body: encodedBody)
            .timeout(_timeout),
        'PUT' => await _http
            .put(uri, headers: headers, body: encodedBody)
            .timeout(_timeout),
        'DELETE' => await _http.delete(uri, headers: headers).timeout(_timeout),
        _ => throw ArgumentError('Unsupported HTTP method $method'),
      };
    } on TimeoutException {
      throw const ApiException(
        statusCode: 0,
        code: 'TIMEOUT',
        message: 'Sync server request timed out.',
        isNetworkError: true,
      );
    } on SocketException catch (e) {
      throw ApiException(
        statusCode: 0,
        code: 'NETWORK_ERROR',
        message: e.message,
        isNetworkError: true,
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        statusCode: 0,
        code: 'NETWORK_ERROR',
        message: e.message,
        isNetworkError: true,
      );
    }

    Map<String, dynamic> decoded = <String, dynamic>{};
    if (response.body.isNotEmpty) {
      final raw = jsonDecode(response.body);
      if (raw is Map<String, dynamic>) {
        decoded = raw;
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded;
    }
    if (allowConflict409Json && response.statusCode == 409) {
      return decoded;
    }

    final errorObj = decoded['error'] as Map<String, dynamic>?;
    throw ApiException(
      statusCode: response.statusCode,
      code: (errorObj?['code'] as String?) ?? 'HTTP_${response.statusCode}',
      message: (errorObj?['message'] as String?) ??
          'Request failed with HTTP ${response.statusCode}.',
    );
  }

  void dispose() {
    if (_ownsHttp) {
      _http.close();
    }
  }
}
