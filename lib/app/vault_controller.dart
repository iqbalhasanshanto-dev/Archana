import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../core/crypto/aead_cipher.dart';
import '../core/crypto/argon2id_kdf.dart';
import '../core/crypto/key_hierarchy.dart';
import '../core/crypto/password_gen.dart';
import '../core/network/api_client.dart';
import '../core/network/hibp_client.dart';
import '../core/network/sync_engine.dart';
import '../core/platform/auto_lock_manager.dart';
import '../core/platform/autofill_bridge.dart';
import '../core/platform/biometric_channel.dart';
import '../core/platform/clipboard_guard.dart';
import '../core/platform/screen_guard.dart';
import '../core/platform/secure_storage.dart';
import '../core/storage/sqlcipher_db.dart';
import '../core/storage/vault_models.dart';
import '../core/storage/vault_portability.dart';

/// High-level lock/onboarding gate state.
enum VaultAuthStage {
  splash,
  onboarding,
  auth,
  unlocked,
}

/// Primary navigation destination inside the unlocked vault shell.
enum ArcanaTab {
  overview,
  vault,
  generator,
}

/// Live encrypted cloud synchronization status.
enum VaultSyncState {
  idle,
  syncing,
  synced,
  offline,
  error,
}

/// Summary of vault security posture derived locally from decrypted items.
final class VaultHealthSummary {
  const VaultHealthSummary({
    required this.score,
    required this.strongCount,
    required this.attentionCount,
    required this.weakItems,
    required this.reusedGroups,
    this.staleItems = const <LoginItem>[],
    this.breachedItems = const <LoginItem>[],
    this.breachCounts = const <String, int>{},
  });

  final int score;
  final int strongCount;
  final int attentionCount;
  final List<LoginItem> weakItems;
  final List<List<LoginItem>> reusedGroups;
  final List<LoginItem> staleItems;
  final List<LoginItem> breachedItems;
  final Map<String, int> breachCounts;
}

/// Local notification item for `10 · Notifications`.
final class ArcanaNotification {
  const ArcanaNotification({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.body,
    required this.timestampLabel,
    required this.actionLabel,
    required this.icon,
    this.isUnread = true,
  });

  final String id;
  final String title;
  final String subtitle;
  final String body;
  final String timestampLabel;
  final String actionLabel;
  final IconData icon;
  final bool isUnread;

  ArcanaNotification copyWith({bool? isUnread}) => ArcanaNotification(
        id: id,
        title: title,
        subtitle: subtitle,
        body: body,
        timestampLabel: timestampLabel,
        actionLabel: actionLabel,
        icon: icon,
        isUnread: isUnread ?? this.isUnread,
      );
}

/// Public (non-secret) bootstrap envelope persisted locally as `vault_meta.json`
/// so the user can unlock their SQLCipher DB with Master Password or RecoveryKey.
///
/// NEVER stores the Master Password, Master Key, KEK, or raw VaultKey.
final class VaultBootstrapEnvelope {
  const VaultBootstrapEnvelope({
    required this.userId,
    required this.fullName,
    required this.email,
    required this.kdfSaltBase64,
    required this.kdfParams,
    required this.encryptedVaultKey,
    required this.recoveryEncryptedVaultKey,
    required this.keyVersion,
  });

  factory VaultBootstrapEnvelope.fromJson(Map<String, dynamic> json) {
    return VaultBootstrapEnvelope(
      userId: json['userId'] as String,
      fullName: json['fullName'] as String,
      email: json['email'] as String,
      kdfSaltBase64: json['kdfSalt'] as String,
      kdfParams:
          Argon2idParams.fromJson(json['kdfParams'] as Map<String, dynamic>),
      encryptedVaultKey: EncryptedPayload.fromBase64Json(
        json['encryptedVaultKey'] as Map<String, dynamic>,
      ),
      recoveryEncryptedVaultKey: EncryptedPayload.fromBase64Json(
        json['recoveryEncryptedVaultKey'] as Map<String, dynamic>,
      ),
      keyVersion: (json['keyVersion'] as num).toInt(),
    );
  }

  final String userId;
  final String fullName;
  final String email;
  final String kdfSaltBase64;
  final Argon2idParams kdfParams;
  final EncryptedPayload encryptedVaultKey;
  final EncryptedPayload recoveryEncryptedVaultKey;
  final int keyVersion;

  Uint8List get kdfSalt => base64Decode(kdfSaltBase64);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'email': email,
        'encryptedVaultKey': encryptedVaultKey.toBase64Json(),
        'fullName': fullName,
        'kdfParams': kdfParams.toJson(),
        'kdfSalt': kdfSaltBase64,
        'keyVersion': keyVersion,
        'recoveryEncryptedVaultKey': recoveryEncryptedVaultKey.toBase64Json(),
        'userId': userId,
      };
}

/// Non-sensitive local security preferences persisted in `vault_prefs.json`.
///
/// Never contains secrets, keys, passwords, or hashes.
final class VaultSecurityPreferences {
  const VaultSecurityPreferences({
    this.biometricsEnabled = false,
    this.autoLockTimeout = AutoLockTimeout.fiveMinutes,
    this.clipboardClearSeconds = 30,
    // Temporarily disabled by default during UI QA so screenshots & recordings work;
    // toggleable in Settings -> Screen capture protection and restore to true for v1.0 release.
    this.screenProtectionEnabled = false,
    this.autofillEnabled = false,
    this.cloudBaseUrl = SyncApiClient.defaultBaseUrl,
    this.cloudDeviceId,
  });

  factory VaultSecurityPreferences.fromJson(Map<String, dynamic> json) {
    return VaultSecurityPreferences(
      biometricsEnabled: json['biometricsEnabled'] as bool? ?? false,
      autoLockTimeout: AutoLockTimeout.fromStorageKey(
        json['autoLockTimeout'] as String?,
      ),
      clipboardClearSeconds:
          (json['clipboardClearSeconds'] as num?)?.toInt() ?? 30,
      screenProtectionEnabled:
          json['screenProtectionEnabled'] as bool? ?? false,
      autofillEnabled: json['autofillEnabled'] as bool? ?? false,
      cloudBaseUrl:
          (json['cloudBaseUrl'] as String?) ?? SyncApiClient.defaultBaseUrl,
      cloudDeviceId: json['cloudDeviceId'] as String?,
    );
  }

  final bool biometricsEnabled;
  final AutoLockTimeout autoLockTimeout;
  final int clipboardClearSeconds;
  final bool screenProtectionEnabled;
  final bool autofillEnabled;
  final String cloudBaseUrl;
  final String? cloudDeviceId;

  VaultSecurityPreferences copyWith({
    bool? biometricsEnabled,
    AutoLockTimeout? autoLockTimeout,
    int? clipboardClearSeconds,
    bool? screenProtectionEnabled,
    bool? autofillEnabled,
    String? cloudBaseUrl,
    String? cloudDeviceId,
  }) {
    return VaultSecurityPreferences(
      biometricsEnabled: biometricsEnabled ?? this.biometricsEnabled,
      autoLockTimeout: autoLockTimeout ?? this.autoLockTimeout,
      clipboardClearSeconds:
          clipboardClearSeconds ?? this.clipboardClearSeconds,
      screenProtectionEnabled:
          screenProtectionEnabled ?? this.screenProtectionEnabled,
      autofillEnabled: autofillEnabled ?? this.autofillEnabled,
      cloudBaseUrl: cloudBaseUrl ?? this.cloudBaseUrl,
      cloudDeviceId: cloudDeviceId ?? this.cloudDeviceId,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'autoLockTimeout': autoLockTimeout.name,
        'autofillEnabled': autofillEnabled,
        'biometricsEnabled': biometricsEnabled,
        'clipboardClearSeconds': clipboardClearSeconds,
        'cloudBaseUrl': cloudBaseUrl,
        if (cloudDeviceId != null) 'cloudDeviceId': cloudDeviceId,
        'screenProtectionEnabled': screenProtectionEnabled,
      };
}

/// Application state controller coordinating Phase 1 cryptography, SQLCipher
/// storage, Phase 2 Flutter UI flows, Phase 3 platform hardening, Phase 4
/// Cloudflare Workers + D1 encrypted sync, and Phase 5 TOTP/HIBP/Portability.
final class VaultController extends ChangeNotifier {
  VaultController({
    Argon2idParams kdfParams = Argon2idParams.production,
    Future<String> Function()? storageDirProvider,
    Uuid? uuid,
    SecureStorage? secureStorage,
    ClipboardGuard? clipboardGuard,
    ScreenGuard? screenGuard,
    SyncApiClient? apiClient,
    SyncEngine? syncEngine,
    HibpClient? hibpClient,
    VaultPortability? portability,
    AutofillBridge? autofillBridge,
    bool autoPromptBiometrics = true,
  }) : this._(
          kdfParams,
          storageDirProvider ?? _defaultStorageDir,
          uuid ?? const Uuid(),
          Argon2idKdf(),
          AeadCipher(),
          PasswordGenerator(),
          secureStorage ?? SecureStorage(),
          clipboardGuard ?? ClipboardGuard(),
          clipboardGuard == null,
          screenGuard ?? ScreenGuard(),
          apiClient ?? SyncApiClient(),
          apiClient == null,
          syncEngine,
          hibpClient ?? HibpClient(),
          hibpClient == null,
          portability ?? VaultPortability(kdfParams: kdfParams),
          autofillBridge ?? AutofillBridge(),
          autoPromptBiometrics,
        );

  VaultController._(
    this._kdfParams,
    this._storageDirProvider,
    this._uuid,
    this._kdf,
    this._cipher,
    this.passwordGenerator,
    this._secureStorage,
    this.clipboardGuard,
    this._ownsClipboardGuard,
    this.screenGuard,
    this._apiClient,
    this._ownsApiClient,
    SyncEngine? syncEngine,
    this._hibpClient,
    this._ownsHibpClient,
    this._portability,
    this._autofillBridge,
    this.autoPromptBiometrics,
  ) {
    _keyHierarchy = KeyHierarchy(kdf: _kdf, cipher: _cipher);
    _syncEngine = syncEngine ?? SyncEngine(apiClient: _apiClient, cipher: _cipher);
  }

  /// Fast test configuration so widget tests run Argon2id in milliseconds.
  factory VaultController.forTesting({
    required String storageDirPath,
    SecureStorage? secureStorage,
    ClipboardGuard? clipboardGuard,
    ScreenGuard? screenGuard,
    SyncApiClient? apiClient,
    SyncEngine? syncEngine,
    HibpClient? hibpClient,
    VaultPortability? portability,
    AutofillBridge? autofillBridge,
    bool autoPromptBiometrics = false,
  }) {
    return VaultController(
      kdfParams: Argon2idParams.fastForTest,
      storageDirProvider: () async => storageDirPath,
      secureStorage: secureStorage,
      clipboardGuard: clipboardGuard,
      screenGuard: screenGuard,
      apiClient: apiClient,
      syncEngine: syncEngine,
      hibpClient: hibpClient,
      portability:
          portability ?? VaultPortability(kdfParams: Argon2idParams.fastForTest),
      autofillBridge: autofillBridge,
      autoPromptBiometrics: autoPromptBiometrics,
    );
  }

  final Argon2idParams _kdfParams;
  final Future<String> Function() _storageDirProvider;
  final Uuid _uuid;
  final Argon2idKdf _kdf;
  final AeadCipher _cipher;
  late final KeyHierarchy _keyHierarchy;
  final PasswordGenerator passwordGenerator;
  final SecureStorage _secureStorage;
  final ClipboardGuard clipboardGuard;
  final bool _ownsClipboardGuard;
  final ScreenGuard screenGuard;
  final SyncApiClient _apiClient;
  final bool _ownsApiClient;
  late final SyncEngine _syncEngine;
  final HibpClient _hibpClient;
  final bool _ownsHibpClient;
  final VaultPortability _portability;
  final AutofillBridge _autofillBridge;
  final bool autoPromptBiometrics;

  bool _systemAutofillActive = false;

  HibpBreachReport? _hibpReport;
  bool _isCheckingBreaches = false;
  int _breachProgressCurrent = 0;
  int _breachProgressTotal = 0;
  String? _breachError;

  VaultDatabase? _db;
  VaultBootstrapEnvelope? _envelope;
  VaultSecurityPreferences _securityPrefs = const VaultSecurityPreferences();
  bool _initialized = false;
  bool _biometricsAvailable = false;
  BiometricType _biometricType = BiometricType.none;

  CloudSession? _cloudSession;
  VaultSyncState _syncState = VaultSyncState.idle;
  String? _syncError;
  int _pendingSyncCount = 0;
  DateTime? _lastSyncedAt;
  bool _syncInFlight = false;
  List<RemoteDevice> _connectedDevices = const <RemoteDevice>[];

  VaultAuthStage _stage = VaultAuthStage.splash;
  ArcanaTab _currentTab = ArcanaTab.overview;
  ThemeMode _themeMode = ThemeMode.dark;
  bool _isBusy = false;
  String? _lastError;

  List<Folder> _folders = const <Folder>[];
  List<VaultItem> _items = const <VaultItem>[];
  List<ActivityEntry> _activities = const <ActivityEntry>[];
  List<ArcanaNotification> _notifications = const <ArcanaNotification>[];

  VaultAuthStage get stage => _stage;
  ArcanaTab get currentTab => _currentTab;
  ThemeMode get themeMode => _themeMode;
  bool get isBusy => _isBusy;
  String? get lastError => _lastError;
  bool get hasExistingVault => _envelope != null;
  String get userFullName => _envelope?.fullName ?? 'Adam James';
  String get userEmail => _envelope?.email ?? '';

  bool get biometricsAvailable => _biometricsAvailable;
  BiometricType get biometricType => _biometricType;
  bool get biometricsEnabled => _securityPrefs.biometricsEnabled;
  AutoLockTimeout get autoLockTimeout => _securityPrefs.autoLockTimeout;
  int get clipboardClearSeconds => _securityPrefs.clipboardClearSeconds;
  bool get screenProtectionEnabled => _securityPrefs.screenProtectionEnabled;
  bool get autofillEnabled => _securityPrefs.autofillEnabled;
  bool get systemAutofillActive => _systemAutofillActive;

  String get cloudBaseUrl => _securityPrefs.cloudBaseUrl;
  bool get isCloudLinked => _cloudSession != null;
  VaultSyncState get syncState => _syncState;
  String? get syncError => _syncError;
  int get pendingSyncCount => _pendingSyncCount;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  List<RemoteDevice> get connectedDevices =>
      List.unmodifiable(_connectedDevices);

  HibpBreachReport? get hibpReport => _hibpReport;
  bool get isCheckingBreaches => _isCheckingBreaches;
  double? get breachProgress => _isCheckingBreaches && _breachProgressTotal > 0
      ? _breachProgressCurrent / _breachProgressTotal
      : null;
  String get breachProgressText => _isCheckingBreaches
      ? 'Checking $_breachProgressCurrent of $_breachProgressTotal unique prefixes…'
      : '';
  String? get breachError => _breachError;

  String get syncStatusLabel {
    if (!isCloudLinked) {
      return 'Encrypted locally · Connect Cloud Sync in Settings';
    }
    return switch (_syncState) {
      VaultSyncState.syncing => 'Syncing encrypted changes…',
      VaultSyncState.synced => _pendingSyncCount > 0
          ? 'Synced · $_pendingSyncCount pending'
          : 'All changes synced · ${_formatRelativeSync(_lastSyncedAt)}',
      VaultSyncState.offline => _pendingSyncCount > 0
          ? 'Offline · $_pendingSyncCount pending'
          : 'Offline · Encrypted locally',
      VaultSyncState.error =>
        _syncError != null ? 'Sync issue · $_syncError' : 'Sync error',
      VaultSyncState.idle => _pendingSyncCount > 0
          ? '$_pendingSyncCount encrypted changes pending sync'
          : 'Cloud sync linked',
    };
  }

  List<Folder> get folders => List.unmodifiable(_folders);
  List<VaultItem> get items => List.unmodifiable(_items);
  List<ActivityEntry> get activities => List.unmodifiable(_activities);
  List<ArcanaNotification> get notifications => List.unmodifiable(_notifications);
  int get unreadNotificationCount =>
      _notifications.where((n) => n.isUnread).length;

  static Future<String> _defaultStorageDir() async {
    final dir = await getApplicationSupportDirectory();
    return dir.path;
  }

  Future<File> _envelopeFile() async {
    final dir = await _storageDirProvider();
    return File(p.join(dir, 'vault_meta.json'));
  }

  Future<File> _prefsFile() async {
    final dir = await _storageDirProvider();
    return File(p.join(dir, 'vault_prefs.json'));
  }

  Future<String> _dbPath() async {
    final dir = await _storageDirProvider();
    return p.join(dir, 'arcana_vault.db');
  }

  Future<void> _loadPreferences() async {
    final file = await _prefsFile();
    if (!file.existsSync()) return;
    try {
      final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      _securityPrefs = VaultSecurityPreferences.fromJson(raw);
    } catch (_) {
      _securityPrefs = const VaultSecurityPreferences();
    }
  }

  Future<void> _savePreferences() async {
    final file = await _prefsFile();
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(jsonEncode(_securityPrefs.toJson()));
  }

  /// Refreshes native biometric hardware availability and modality.
  Future<void> refreshBiometricAvailability() async {
    _biometricsAvailable = await _secureStorage.isBiometricAvailable();
    _biometricType = _biometricsAvailable
        ? await _secureStorage.getBiometricType()
        : BiometricType.none;
    notifyListeners();
  }

  /// Checks whether a local vault already exists and advances from Splash.
  Future<void> initialize({bool skipSplashDelay = false}) async {
    if (_initialized) {
      unawaited(refreshBiometricAvailability());
      return;
    }
    _initialized = true;
    if (!skipSplashDelay) {
      await Future<void>.delayed(const Duration(milliseconds: 900));
    }
    await _loadPreferences();

    final file = await _envelopeFile();
    if (file.existsSync()) {
      final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      _envelope = VaultBootstrapEnvelope.fromJson(raw);
      if (_db == null || !_db!.isUnlocked) {
        _stage = VaultAuthStage.auth;
      }
    } else {
      _envelope = null;
      _stage = VaultAuthStage.onboarding;
    }
    notifyListeners();

    await screenGuard.setProtected(_securityPrefs.screenProtectionEnabled);
    await refreshBiometricAvailability();
  }

  void setStage(VaultAuthStage next) {
    _stage = next;
    _lastError = null;
    notifyListeners();
  }

  void setTab(ArcanaTab tab) {
    _currentTab = tab;
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    notifyListeners();
  }

  void clearError() {
    if (_lastError == null) return;
    _lastError = null;
    notifyListeners();
  }

  /// Creates a new zero-knowledge vault locally and returns the formatted
  /// `RecoveryKey` string (`13 × 4` Base32 chunks) to display once for backup.
  ///
  /// When [autoUnlock] is `false`, the SQLCipher database is initialized and
  /// opened in memory while keeping [stage] on [VaultAuthStage.onboarding] until
  /// [completeOnboarding] is called after Recovery Key + Appearance steps.
  Future<String> createVault({
    required String fullName,
    required String email,
    required String masterPassword,
    bool autoUnlock = true,
  }) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();

    final userId = _uuid.v4();
    final salt = _kdf.generateSalt(_kdfParams.saltLength);
    final secrets = await _kdf.deriveAll(
      masterPassword: masterPassword,
      salt: salt,
      params: _kdfParams,
    );
    final vaultKey = _keyHierarchy.generateVaultKey();
    final recoveryKey = _keyHierarchy.generateRecoveryKey();

    try {
      final bundle = _keyHierarchy.wrapVaultKey(
        vaultKey: vaultKey,
        kek: secrets.kek,
        recoveryKey: recoveryKey,
        userId: userId,
        keyVersion: 1,
      );

      final envelope = VaultBootstrapEnvelope(
        userId: userId,
        fullName: fullName.trim(),
        email: email.trim().toLowerCase(),
        kdfSaltBase64: base64Encode(salt),
        kdfParams: _kdfParams,
        encryptedVaultKey: bundle.encryptedVaultKey,
        recoveryEncryptedVaultKey: bundle.recoveryEncryptedVaultKey,
        keyVersion: 1,
      );

      final envFile = await _envelopeFile();
      envFile.parent.createSync(recursive: true);
      envFile.writeAsStringSync(jsonEncode(envelope.toJson()));
      _envelope = envelope;

      final db = VaultDatabase(
        dbPath: await _dbPath(),
        cipher: _cipher,
        keyHierarchy: _keyHierarchy,
      );
      await db.unlock(vaultKey);
      db.setMetadata('user_id', userId);
      db.setMetadata('email', envelope.email);

      final now = DateTime.now().toUtc();
      db.putFolder(
        Folder(
          id: _uuid.v4(),
          name: 'Personal',
          description: 'Everyday essentials',
          colorHex: '#C6FF3A',
          createdAt: now,
          updatedAt: now,
        ),
      );
      db.logActivity(
        ActivityEntry(
          id: _uuid.v4(),
          title: 'Arcana Vault',
          action: 'Vault created',
          createdAt: now,
        ),
      );

      _db = db;
      _reloadDecryptedState();
      _seedInitialNotifications();
      if (autoUnlock) {
        _stage = VaultAuthStage.unlocked;
        _currentTab = ArcanaTab.overview;
      }
      return recoveryKey.format();
    } catch (e) {
      _lastError = 'Failed to create vault: $e';
      rethrow;
    } finally {
      secrets.wipeAll();
      vaultKey.wipe();
      recoveryKey.wipe();
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Advances from onboarding to the unlocked shell after Recovery Key backup
  /// and theme selection complete.
  void completeOnboarding() {
    if (_db == null || !_db!.isUnlocked) return;
    _stage = VaultAuthStage.unlocked;
    _currentTab = ArcanaTab.overview;
    unawaited(syncAutofillIndexIfEnabled());
    notifyListeners();
  }

  /// Unlocks the existing local SQLCipher vault using [masterPassword].
  Future<bool> unlockWithPassword(String masterPassword) async {
    final env = _envelope;
    if (env == null) {
      _lastError = 'No local vault found.';
      notifyListeners();
      return false;
    }

    _isBusy = true;
    _lastError = null;
    notifyListeners();

    final secrets = await _kdf.deriveAll(
      masterPassword: masterPassword,
      salt: env.kdfSalt,
      params: env.kdfParams,
    );

    try {
      final vaultKey = _keyHierarchy.unwrapVaultKeyWithKek(
        encryptedVaultKey: env.encryptedVaultKey,
        kek: secrets.kek,
        userId: env.userId,
        keyVersion: env.keyVersion,
      );
      try {
        final db = VaultDatabase(
          dbPath: await _dbPath(),
          cipher: _cipher,
          keyHierarchy: _keyHierarchy,
        );
        await db.unlock(vaultKey);
        _db = db;
        _loadCloudSessionFromDb(db);
        _reloadDecryptedState();
        if (_notifications.isEmpty) {
          _seedInitialNotifications();
        }
        _stage = VaultAuthStage.unlocked;
        await _ingestStagedAutofillSaves(db);
        await syncAutofillIndexIfEnabled();
        if (isCloudLinked) {
          unawaited(syncNow());
        }
        return true;
      } finally {
        vaultKey.wipe();
      }
    } on AeadAuthenticationException {
      _lastError = 'Incorrect master password.';
      return false;
    } catch (e) {
      _lastError = 'Unable to unlock vault: $e';
      return false;
    } finally {
      secrets.wipeAll();
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Recovers access using the offline [recoveryKeyText] and sets a new
  /// Master Password without re-encrypting vault items.
  Future<bool> recoverWithRecoveryKey({
    required String recoveryKeyText,
    required String newMasterPassword,
  }) async {
    final env = _envelope;
    if (env == null) return false;

    _isBusy = true;
    _lastError = null;
    notifyListeners();

    RecoveryKey? rk;
    try {
      rk = RecoveryKey.parse(recoveryKeyText);
      final vaultKey = _keyHierarchy.unwrapVaultKeyWithRecoveryKey(
        recoveryEncryptedVaultKey: env.recoveryEncryptedVaultKey,
        recoveryKey: rk,
        userId: env.userId,
        keyVersion: env.keyVersion,
      );
      try {
        final rotation = await _keyHierarchy.rotateMasterPassword(
          currentVaultKey: vaultKey,
          newMasterPassword: newMasterPassword,
          userId: env.userId,
          keyVersion: env.keyVersion,
          params: env.kdfParams,
        );
        try {
          final updatedEnv = VaultBootstrapEnvelope(
            userId: env.userId,
            fullName: env.fullName,
            email: env.email,
            kdfSaltBase64: base64Encode(rotation.newSalt),
            kdfParams: env.kdfParams,
            encryptedVaultKey: rotation.newEncryptedVaultKey,
            recoveryEncryptedVaultKey: env.recoveryEncryptedVaultKey,
            keyVersion: env.keyVersion,
          );
          final file = await _envelopeFile();
          file.writeAsStringSync(jsonEncode(updatedEnv.toJson()));
          _envelope = updatedEnv;

          final db = VaultDatabase(
            dbPath: await _dbPath(),
            cipher: _cipher,
            keyHierarchy: _keyHierarchy,
          );
          await db.unlock(vaultKey);
          _db = db;
          _loadCloudSessionFromDb(db);
          _reloadDecryptedState();
          _stage = VaultAuthStage.unlocked;
          await _ingestStagedAutofillSaves(db);
          await syncAutofillIndexIfEnabled();
          if (_cloudSession != null) {
            final authVerifierB64 =
                rotation.newSecrets.authKey.runUnlocked(base64Encode);
            try {
              await _apiClient.updateKeyEnvelope(
                session: _cloudSession!,
                encryptedVaultKey: updatedEnv.encryptedVaultKey,
                kdfSaltBase64: updatedEnv.kdfSaltBase64,
                kdfParams: updatedEnv.kdfParams,
                authVerifierBase64: authVerifierB64,
                keyVersion: updatedEnv.keyVersion,
                onSessionRefreshed: _persistUpdatedCloudSession,
              );
            } catch (_) {
              // Offline rotation succeeds locally; cloud envelope syncs on demand.
            }
          }
          return true;
        } finally {
          rotation.newSecrets.wipeAll();
        }
      } finally {
        vaultKey.wipe();
      }
    } on FormatException catch (e) {
      _lastError = e.message;
      return false;
    } on AeadAuthenticationException {
      _lastError = 'Invalid recovery key.';
      return false;
    } finally {
      rk?.wipe();
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Rotates the Master Password while keeping all encrypted items intact.
  Future<bool> changeMasterPassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final env = _envelope;
    if (env == null) return false;

    _isBusy = true;
    _lastError = null;
    notifyListeners();

    final currentSecrets = await _kdf.deriveAll(
      masterPassword: currentPassword,
      salt: env.kdfSalt,
      params: env.kdfParams,
    );
    try {
      final vaultKey = _keyHierarchy.unwrapVaultKeyWithKek(
        encryptedVaultKey: env.encryptedVaultKey,
        kek: currentSecrets.kek,
        userId: env.userId,
        keyVersion: env.keyVersion,
      );
      try {
        final rotation = await _keyHierarchy.rotateMasterPassword(
          currentVaultKey: vaultKey,
          newMasterPassword: newPassword,
          userId: env.userId,
          keyVersion: env.keyVersion,
          params: env.kdfParams,
        );
        try {
          final updatedEnv = VaultBootstrapEnvelope(
            userId: env.userId,
            fullName: env.fullName,
            email: env.email,
            kdfSaltBase64: base64Encode(rotation.newSalt),
            kdfParams: env.kdfParams,
            encryptedVaultKey: rotation.newEncryptedVaultKey,
            recoveryEncryptedVaultKey: env.recoveryEncryptedVaultKey,
            keyVersion: env.keyVersion,
          );
          final file = await _envelopeFile();
          file.writeAsStringSync(jsonEncode(updatedEnv.toJson()));
          _envelope = updatedEnv;

          _db?.logActivity(
            ActivityEntry(
              id: _uuid.v4(),
              title: 'Master password',
              action: 'Master password rotated',
              createdAt: DateTime.now().toUtc(),
            ),
          );
          if (_cloudSession != null) {
            final authVerifierB64 =
                rotation.newSecrets.authKey.runUnlocked(base64Encode);
            try {
              await _apiClient.updateKeyEnvelope(
                session: _cloudSession!,
                encryptedVaultKey: updatedEnv.encryptedVaultKey,
                kdfSaltBase64: updatedEnv.kdfSaltBase64,
                kdfParams: updatedEnv.kdfParams,
                authVerifierBase64: authVerifierB64,
                keyVersion: updatedEnv.keyVersion,
                onSessionRefreshed: _persistUpdatedCloudSession,
              );
            } catch (_) {
              // Offline rotation succeeds locally.
            }
          }
          _reloadDecryptedState();
          return true;
        } finally {
          rotation.newSecrets.wipeAll();
        }
      } finally {
        vaultKey.wipe();
      }
    } on AeadAuthenticationException {
      _lastError = 'Current master password is incorrect.';
      return false;
    } finally {
      currentSecrets.wipeAll();
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Locks the SQLCipher vault, wipes keys, and clears in-memory decrypted items.
  void lockVault() {
    _db?.lock();
    _db = null;
    _cloudSession = null;
    _connectedDevices = const <RemoteDevice>[];
    _syncState = VaultSyncState.idle;
    _pendingSyncCount = 0;
    _folders = const <Folder>[];
    _items = const <VaultItem>[];
    _activities = const <ActivityEntry>[];
    _hibpReport = null;
    _breachError = null;
    _lastError = null;
    _stage = _envelope == null ? VaultAuthStage.onboarding : VaultAuthStage.auth;
    notifyListeners();
  }

  /// Logs out of this device and irreversibly erases all local encrypted vault
  /// data (`arcana_vault.db`, `vault_meta.json`, `vault_prefs.json`),
  /// biometric Keychain/Keystore keys, and local autofill caches.
  Future<void> deleteLocalVaultData() async {
    _db?.lock();
    _db = null;

    try {
      await _secureStorage.clearBiometricVaultKey();
    } catch (_) {
      // Best-effort purge when running on hosts without biometric storage.
    }
    try {
      await _autofillBridge.clearAutofillIndex();
    } catch (_) {
      // Best-effort purge when running on hosts without autofill storage.
    }

    final dbPath = await _dbPath();
    for (final candidate in <File>[
      File(dbPath),
      File('$dbPath-wal'),
      File('$dbPath-shm'),
      File('$dbPath-journal'),
      await _envelopeFile(),
      await _prefsFile(),
    ]) {
      if (candidate.existsSync()) {
        candidate.deleteSync();
      }
    }

    _envelope = null;
    _cloudSession = null;
    _connectedDevices = const <RemoteDevice>[];
    _syncState = VaultSyncState.idle;
    _syncError = null;
    _pendingSyncCount = 0;
    _lastSyncedAt = null;
    _folders = const <Folder>[];
    _items = const <VaultItem>[];
    _activities = const <ActivityEntry>[];
    _notifications = const <ArcanaNotification>[];
    _hibpReport = null;
    _breachError = null;
    _systemAutofillActive = false;
    _securityPrefs = const VaultSecurityPreferences();
    _lastError = null;
    _stage = VaultAuthStage.onboarding;

    await screenGuard.setProtected(_securityPrefs.screenProtectionEnabled);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Biometrics & Platform Hardening (Phase 3)
  // ---------------------------------------------------------------------------

  /// Wraps and stores the unlocked `VaultKey` inside hardware-backed
  /// biometric storage (Keychain + Touch ID on macOS; AndroidKeyStore +
  /// BiometricPrompt on Android). Never stores the Master Password.
  Future<bool> enableBiometricUnlock() async {
    final db = _db;
    if (db == null || !db.isUnlocked) {
      _lastError = 'Unlock your vault before enabling biometrics.';
      notifyListeners();
      return false;
    }

    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      await refreshBiometricAvailability();
      if (!_biometricsAvailable) {
        _lastError = 'Biometric hardware is not configured on this device.';
        return false;
      }
      await db.runWithVaultKey(
        (vaultKey) => _secureStorage.saveBiometricVaultKey(
          vaultKey,
          localizedReason:
              'Enable ${_biometricType.displayName} unlock for Arcana',
        ),
      );
      _securityPrefs = _securityPrefs.copyWith(biometricsEnabled: true);
      await _savePreferences();

      db.logActivity(
        ActivityEntry(
          id: _uuid.v4(),
          title: _biometricType.displayName,
          action: 'Biometric unlock enabled',
          createdAt: DateTime.now().toUtc(),
        ),
      );
      _reloadDecryptedState();
      return true;
    } on PlatformSecurityException catch (e) {
      _lastError = e.isUserCancelled ? null : e.message;
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Disables biometric unlock and purges any wrapped `VaultKey` from
  /// native Keychain / AndroidKeyStore.
  Future<void> disableBiometricUnlock() async {
    _securityPrefs = _securityPrefs.copyWith(biometricsEnabled: false);
    await _savePreferences();
    try {
      await _secureStorage.clearBiometricVaultKey();
    } on PlatformSecurityException catch (e) {
      _lastError = e.message;
    }

    final db = _db;
    if (db != null && db.isUnlocked) {
      db.logActivity(
        ActivityEntry(
          id: _uuid.v4(),
          title: 'Security',
          action: 'Biometric unlock disabled',
          createdAt: DateTime.now().toUtc(),
        ),
      );
      _reloadDecryptedState();
    }
    notifyListeners();
  }

  /// Prompts native biometrics, unwraps the stored `VaultKey`, and unlocks the
  /// SQLCipher database.
  Future<bool> unlockWithBiometrics() async {
    final env = _envelope;
    if (env == null || !_securityPrefs.biometricsEnabled) {
      return false;
    }

    _isBusy = true;
    _lastError = null;
    notifyListeners();

    try {
      final vaultKey = await _secureStorage.readBiometricVaultKey(
        localizedReason: 'Unlock your Arcana vault',
      );
      try {
        final db = VaultDatabase(
          dbPath: await _dbPath(),
          cipher: _cipher,
          keyHierarchy: _keyHierarchy,
        );
        await db.unlock(vaultKey);
        db.logActivity(
          ActivityEntry(
            id: _uuid.v4(),
            title: _biometricType.displayName,
            action: 'Vault unlocked with biometrics',
            createdAt: DateTime.now().toUtc(),
          ),
        );
        _db = db;
        _loadCloudSessionFromDb(db);
        _reloadDecryptedState();
        if (_notifications.isEmpty) {
          _seedInitialNotifications();
        }
        _stage = VaultAuthStage.unlocked;
        await screenGuard.setProtected(_securityPrefs.screenProtectionEnabled);
        await _ingestStagedAutofillSaves(db);
        await syncAutofillIndexIfEnabled();
        if (isCloudLinked) {
          unawaited(syncNow());
        }
        return true;
      } finally {
        vaultKey.wipe();
      }
    } on PlatformSecurityException catch (e) {
      if (e.code == 'KEY_NOT_FOUND' || e.code == 'BIOMETRIC_INVALIDATED') {
        _securityPrefs = _securityPrefs.copyWith(biometricsEnabled: false);
        await _savePreferences();
      }
      _lastError = e.isUserCancelled ? null : e.message;
      return false;
    } catch (e) {
      _lastError = 'Unable to unlock with biometrics: $e';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> setAutoLockTimeout(AutoLockTimeout timeout) async {
    _securityPrefs = _securityPrefs.copyWith(autoLockTimeout: timeout);
    await _savePreferences();
    notifyListeners();
  }

  Future<void> setClipboardClearSeconds(int seconds) async {
    _securityPrefs = _securityPrefs.copyWith(clipboardClearSeconds: seconds);
    await _savePreferences();
    notifyListeners();
  }

  Future<void> setScreenProtectionEnabled(bool enabled) async {
    _securityPrefs = _securityPrefs.copyWith(screenProtectionEnabled: enabled);
    await _savePreferences();
    await screenGuard.setProtected(enabled);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Native OS Autofill (Phase 6)
  // ---------------------------------------------------------------------------

  Future<void> refreshAutofillStatus() async {
    _systemAutofillActive = await _autofillBridge.isAutofillEnabledBySystem();
    notifyListeners();
  }

  Future<bool> openSystemAutofillSettings() async {
    final opened = await _autofillBridge.openSystemAutofillSettings();
    await refreshAutofillStatus();
    return opened;
  }

  Future<void> setAutofillEnabled(bool enabled) async {
    _securityPrefs = _securityPrefs.copyWith(autofillEnabled: enabled);
    await _savePreferences();
    if (enabled) {
      await syncAutofillIndexIfEnabled();
      await refreshAutofillStatus();
    } else {
      await _autofillBridge.clearAutofillIndex();
    }
    notifyListeners();
  }

  Future<void> syncAutofillIndexIfEnabled() async {
    if (!_securityPrefs.autofillEnabled) return;
    final db = _db;
    if (db == null || !db.isUnlocked) return;

    final entries = _items
        .whereType<LoginItem>()
        .where((l) => !l.isDeleted)
        .map(AutofillEntry.fromLogin)
        .toList(growable: false);
    await _autofillBridge.syncAutofillIndex(entries);
  }

  Future<void> _ingestStagedAutofillSaves(VaultDatabase db) async {
    if (!_securityPrefs.autofillEnabled) return;
    final pending = await _autofillBridge.consumePendingSaves();
    if (pending.isEmpty) return;

    final now = DateTime.now().toUtc();
    for (final item in pending) {
      final urls = <String>[
        if (item.url != null && item.url!.trim().isNotEmpty) item.url!.trim(),
        if (item.packageName != null && item.packageName!.trim().isNotEmpty)
          'androidapp://${item.packageName!.trim()}',
      ];
      final login = LoginItem(
        id: _uuid.v4(),
        name: item.title,
        createdAt: now,
        updatedAt: now,
        username: item.username,
        password: item.password,
        urls: urls,
      );
      db.putItem(login);
      db.logActivity(
        ActivityEntry(
          id: _uuid.v4(),
          title: login.name,
          action: 'Saved from OS Autofill',
          itemId: login.id,
          createdAt: now,
        ),
      );
    }
    _reloadDecryptedState();
  }

  /// Copies a sensitive secret via [ClipboardGuard] (OS sensitive/concealed
  /// flags + timed auto-clear) and optionally records a vault copy event.
  Future<void> copySecret({
    required String label,
    required String secret,
    VaultItem? item,
  }) async {
    await clipboardGuard.copySecret(
      label: label,
      secret: secret,
      ttlSeconds: _securityPrefs.clipboardClearSeconds,
    );
    if (item != null) {
      recordCopyEvent(item, label);
    }
  }

  // ---------------------------------------------------------------------------
  // Cloudflare Zero-Knowledge Sync (Phase 4)
  // ---------------------------------------------------------------------------

  Future<SendOtpResult> sendVerificationOtp(
    String email, {
    String? baseUrl,
  }) {
    final targetUrl = (baseUrl ?? _securityPrefs.cloudBaseUrl).trim();
    return _apiClient.sendOtp(baseUrl: targetUrl, email: email);
  }

  Future<bool> verifyEmailOtp(
    String email,
    String code, {
    String? baseUrl,
  }) {
    final targetUrl = (baseUrl ?? _securityPrefs.cloudBaseUrl).trim();
    return _apiClient.verifyOtp(
      baseUrl: targetUrl,
      email: email,
      code: code,
    );
  }

  Future<void> setCloudBaseUrl(String baseUrl) async {
    final trimmed = baseUrl.trim();
    if (trimmed.isEmpty) return;
    _securityPrefs = _securityPrefs.copyWith(cloudBaseUrl: trimmed);
    await _savePreferences();
    final session = _cloudSession;
    final db = _db;
    if (session != null && db != null && db.isUnlocked) {
      await _persistUpdatedCloudSession(session.copyWith(baseUrl: trimmed));
    }
    notifyListeners();
  }

  /// Registers the currently unlocked local vault with Cloudflare Workers + D1
  /// without ever sending plaintext secrets or Master Key.
  Future<bool> linkCloudAccount({
    required String masterPassword,
    String? baseUrl,
    String? deviceName,
  }) async {
    final db = _db;
    final env = _envelope;
    if (db == null || !db.isUnlocked || env == null) {
      _lastError = 'Unlock your vault before linking Cloud Sync.';
      notifyListeners();
      return false;
    }

    final targetUrl = (baseUrl ?? _securityPrefs.cloudBaseUrl).trim();
    _isBusy = true;
    _lastError = null;
    notifyListeners();

    final secrets = await _kdf.deriveAll(
      masterPassword: masterPassword,
      salt: env.kdfSalt,
      params: env.kdfParams,
    );
    try {
      // Verify Master Password locally before transmitting AuthKey verifier.
      final checkVk = _keyHierarchy.unwrapVaultKeyWithKek(
        encryptedVaultKey: env.encryptedVaultKey,
        kek: secrets.kek,
        userId: env.userId,
        keyVersion: env.keyVersion,
      );
      checkVk.wipe();

      final authVerifier = secrets.authKey.runUnlocked(base64Encode);
      final authResult = await _apiClient.register(
        baseUrl: targetUrl,
        userId: env.userId,
        email: env.email,
        authVerifierBase64: authVerifier,
        kdfSaltBase64: env.kdfSaltBase64,
        kdfParams: env.kdfParams,
        encryptedVaultKey: env.encryptedVaultKey,
        recoveryEncryptedVaultKey: env.recoveryEncryptedVaultKey,
        deviceName: deviceName ?? _defaultDeviceName(),
        platform: _currentPlatformWire(),
      );

      final session = CloudSession(
        baseUrl: targetUrl,
        userId: authResult.userId,
        deviceId: authResult.deviceId,
        accessToken: authResult.accessToken,
        refreshToken: authResult.refreshToken,
        keyVersion: authResult.keyVersion,
      );
      _securityPrefs = _securityPrefs.copyWith(
        cloudBaseUrl: targetUrl,
        cloudDeviceId: authResult.deviceId,
      );
      await _savePreferences();
      await _persistUpdatedCloudSession(session);
      db.logActivity(
        ActivityEntry(
          id: _uuid.v4(),
          title: 'Cloud sync',
          action: 'Cloud account linked',
          createdAt: DateTime.now().toUtc(),
        ),
      );
      _reloadDecryptedState();
      await syncNow();
      return true;
    } on AeadAuthenticationException {
      _lastError = 'Master password does not match this vault.';
      return false;
    } on ApiException catch (e) {
      _lastError = e.message;
      return false;
    } finally {
      secrets.wipeAll();
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Signs into an existing synced Arcana account on this device (Mac or
  /// Android), downloads wrapped `VaultKey`, unwraps it locally, unlocks
  /// SQLCipher, and pulls encrypted items from Cloudflare D1.
  Future<bool> signInExistingCloudVault({
    required String email,
    required String masterPassword,
    String fullName = 'Adam James',
    String? baseUrl,
    String? deviceName,
  }) async {
    final targetUrl = (baseUrl ?? _securityPrefs.cloudBaseUrl).trim();
    _isBusy = true;
    _lastError = null;
    notifyListeners();

    try {
      final remoteKdf = await _apiClient.fetchKdfParams(
        baseUrl: targetUrl,
        email: email,
      );
      final saltBytes = base64Decode(remoteKdf.kdfSaltBase64);
      final secrets = await _kdf.deriveAll(
        masterPassword: masterPassword,
        salt: saltBytes,
        params: remoteKdf.kdfParams,
      );

      try {
        final authVerifier = secrets.authKey.runUnlocked(base64Encode);
        final loginRes = await _apiClient.login(
          baseUrl: targetUrl,
          email: email,
          authVerifierBase64: authVerifier,
          deviceId: _securityPrefs.cloudDeviceId,
          deviceName: deviceName ?? _defaultDeviceName(),
          platform: _currentPlatformWire(),
        );

        final remoteEncVk = loginRes.encryptedVaultKey;
        final remoteRecVk = loginRes.recoveryEncryptedVaultKey;
        if (remoteEncVk == null || remoteRecVk == null) {
          _lastError = 'Server returned incomplete vault key envelope.';
          return false;
        }

        final vaultKey = _keyHierarchy.unwrapVaultKeyWithKek(
          encryptedVaultKey: remoteEncVk,
          kek: secrets.kek,
          userId: loginRes.userId,
          keyVersion: loginRes.keyVersion,
        );

        try {
          final envelope = VaultBootstrapEnvelope(
            userId: loginRes.userId,
            fullName: fullName.trim().isEmpty ? 'Arcana User' : fullName.trim(),
            email: email.trim().toLowerCase(),
            kdfSaltBase64: loginRes.kdfSaltBase64 ?? remoteKdf.kdfSaltBase64,
            kdfParams: loginRes.kdfParams ?? remoteKdf.kdfParams,
            encryptedVaultKey: remoteEncVk,
            recoveryEncryptedVaultKey: remoteRecVk,
            keyVersion: loginRes.keyVersion,
          );
          final envFile = await _envelopeFile();
          envFile.parent.createSync(recursive: true);
          envFile.writeAsStringSync(jsonEncode(envelope.toJson()));
          _envelope = envelope;
          _initialized = true;

          final db = VaultDatabase(
            dbPath: await _dbPath(),
            cipher: _cipher,
            keyHierarchy: _keyHierarchy,
          );
          await db.unlock(vaultKey);
          db.setMetadata('user_id', loginRes.userId);
          db.setMetadata('email', envelope.email);

          final session = CloudSession(
            baseUrl: targetUrl,
            userId: loginRes.userId,
            deviceId: loginRes.deviceId,
            accessToken: loginRes.accessToken,
            refreshToken: loginRes.refreshToken,
            keyVersion: loginRes.keyVersion,
          );
          _db = db;
          _securityPrefs = _securityPrefs.copyWith(
            cloudBaseUrl: targetUrl,
            cloudDeviceId: loginRes.deviceId,
          );
          await _savePreferences();
          await _persistUpdatedCloudSession(session);

          db.logActivity(
            ActivityEntry(
              id: _uuid.v4(),
              title: deviceName ?? _defaultDeviceName(),
              action: 'Signed in via Cloud Sync',
              createdAt: DateTime.now().toUtc(),
            ),
          );
          _reloadDecryptedState();
          _seedInitialNotifications();
          if (loginRes.devicesCount > 1 || loginRes.isNewDevice) {
            _addNewDeviceNotification(deviceName ?? _defaultDeviceName());
          }
          _stage = VaultAuthStage.unlocked;
          _currentTab = ArcanaTab.overview;
          await screenGuard.setProtected(
            _securityPrefs.screenProtectionEnabled,
          );
          await syncAutofillIndexIfEnabled();
          await syncNow();
          return true;
        } finally {
          vaultKey.wipe();
        }
      } finally {
        secrets.wipeAll();
      }
    } on ApiException catch (e) {
      _lastError = e.message;
      return false;
    } on AeadAuthenticationException {
      _lastError = 'Unable to decrypt vault key with entered password.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Synchronizes outbox mutations and pulls encrypted deltas from Cloudflare D1.
  Future<SyncRunResult?> syncNow() async {
    final db = _db;
    final session = _cloudSession;
    if (_syncInFlight || db == null || !db.isUnlocked || session == null) {
      return null;
    }

    _syncInFlight = true;
    _syncState = VaultSyncState.syncing;
    _syncError = null;
    notifyListeners();

    try {
      final result = await _syncEngine.synchronize(
        db: db,
        session: session,
        onSessionRefreshed: _persistUpdatedCloudSession,
      );
      _lastSyncedAt = result.syncedAt;
      _syncState = VaultSyncState.synced;
      _reloadDecryptedState();
      await syncAutofillIndexIfEnabled();
      return result;
    } on ApiException catch (e) {
      if (e.isNetworkError) {
        _syncState = VaultSyncState.offline;
      } else if (e.statusCode == 401) {
        _syncState = VaultSyncState.error;
        _syncError = 'Session revoked or expired. Re-link in Settings.';
        _cloudSession = null;
        db.setMetadata('cloud_session', '');
      } else {
        _syncState = VaultSyncState.error;
        _syncError = e.message;
      }
      _reloadDecryptedState();
      return null;
    } catch (e) {
      _syncState = VaultSyncState.error;
      _syncError = e.toString();
      _reloadDecryptedState();
      return null;
    } finally {
      _syncInFlight = false;
      notifyListeners();
    }
  }

  void scheduleBackgroundSync() {
    if (!isCloudLinked || _db == null || !_db!.isUnlocked) return;
    unawaited(syncNow());
  }

  Future<void> refreshDevices() async {
    final session = _cloudSession;
    if (session == null) return;
    try {
      _connectedDevices = await _apiClient.listDevices(
        session: session,
        onSessionRefreshed: _persistUpdatedCloudSession,
      );
      if (_connectedDevices.length > 1 &&
          !_notifications.any((n) => n.id == 'notif-new-device')) {
        _addNewDeviceNotification(_connectedDevices.first.deviceName);
      }
      notifyListeners();
    } on ApiException catch (e) {
      _syncError = e.message;
      notifyListeners();
    }
  }

  Future<bool> revokeDevice(String deviceId) async {
    final session = _cloudSession;
    if (session == null) return false;
    try {
      await _apiClient.revokeDevice(
        session: session,
        deviceId: deviceId,
        onSessionRefreshed: _persistUpdatedCloudSession,
      );
      if (deviceId == session.deviceId) {
        await disconnectCloudSync();
      } else {
        await refreshDevices();
      }
      return true;
    } on ApiException catch (e) {
      _syncError = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<void> disconnectCloudSync() async {
    _cloudSession = null;
    _connectedDevices = const <RemoteDevice>[];
    _syncState = VaultSyncState.idle;
    _syncError = null;
    final db = _db;
    if (db != null && db.isUnlocked) {
      db.setMetadata('cloud_session', '');
    }
    notifyListeners();
  }

  void _loadCloudSessionFromDb(VaultDatabase db) {
    final rawSession = db.getMetadata('cloud_session');
    if (rawSession != null && rawSession.isNotEmpty) {
      try {
        _cloudSession = CloudSession.fromJson(
          jsonDecode(rawSession) as Map<String, dynamic>,
        );
      } catch (_) {
        _cloudSession = null;
      }
    } else {
      _cloudSession = null;
    }
    final rawTs = db.getMetadata(SyncEngine.metaLastSyncedAt);
    final ms = rawTs != null ? int.tryParse(rawTs) : null;
    _lastSyncedAt =
        ms != null ? DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true) : null;
    _syncState =
        _cloudSession != null && _lastSyncedAt != null
            ? VaultSyncState.synced
            : VaultSyncState.idle;
  }

  Future<void> _persistUpdatedCloudSession(CloudSession updated) async {
    _cloudSession = updated;
    final db = _db;
    if (db != null && db.isUnlocked) {
      db.setMetadata('cloud_session', jsonEncode(updated.toJson()));
    }
  }

  void _addNewDeviceNotification(String deviceName) {
    final next = ArcanaNotification(
      id: 'notif-new-device',
      title: 'New device signed in',
      subtitle: '$deviceName connected to encrypted sync',
      body:
          'Review connected devices in Settings at any time to revoke access.',
      timestampLabel: 'Just now',
      actionLabel: 'View settings',
      icon: Icons.devices_outlined,
      isUnread: true,
    );
    _notifications = <ArcanaNotification>[
      next,
      ..._notifications.where((n) => n.id != 'notif-new-device'),
    ];
  }

  static String _currentPlatformWire() => Platform.isAndroid ? 'android' : 'macos';

  static String _defaultDeviceName() {
    final host = Platform.localHostname.trim();
    if (host.isNotEmpty) return host;
    return Platform.isAndroid ? 'Android Device' : 'MacBook';
  }

  static String _formatRelativeSync(DateTime? ts) {
    if (ts == null) return 'Ready';
    final diff = DateTime.now().toUtc().difference(ts);
    if (diff.inSeconds < 45) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  // ---------------------------------------------------------------------------
  // Vault CRUD
  // ---------------------------------------------------------------------------

  Future<Folder> saveFolder({
    String? id,
    required String name,
    String? description,
    String colorHex = '#C6FF3A',
  }) async {
    final db = _requireUnlockedDb();
    final now = DateTime.now().toUtc();
    final existing = id != null ? db.getFolder(id) : null;
    final folder = Folder(
      id: id ?? _uuid.v4(),
      name: name.trim(),
      description: description?.trim().isEmpty ?? true ? null : description!.trim(),
      colorHex: colorHex,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
      syncVersion: existing?.syncVersion ?? 0,
    );
    db.putFolder(folder);
    db.logActivity(
      ActivityEntry(
        id: _uuid.v4(),
        title: folder.name,
        action: existing == null ? 'Folder created' : 'Folder updated',
        createdAt: now,
      ),
    );
    _reloadDecryptedState();
    notifyListeners();
    scheduleBackgroundSync();
    return folder;
  }

  Future<void> saveItem(VaultItem item, {bool isNew = false}) async {
    final db = _requireUnlockedDb();
    final now = DateTime.now().toUtc();
    db.putItem(item);
    db.logActivity(
      ActivityEntry(
        id: _uuid.v4(),
        title: item.name,
        action: isNew
            ? '${_labelForType(item.itemType)} created'
            : '${_labelForType(item.itemType)} updated',
        itemId: item.id,
        createdAt: now,
      ),
    );
    _reloadDecryptedState();
    await syncAutofillIndexIfEnabled();
    notifyListeners();
    scheduleBackgroundSync();
  }

  Future<void> deleteItem(VaultItem item) async {
    final db = _requireUnlockedDb();
    final now = DateTime.now().toUtc();
    db.deleteItem(item.id, now: now);
    db.logActivity(
      ActivityEntry(
        id: _uuid.v4(),
        title: item.name,
        action: '${_labelForType(item.itemType)} deleted',
        itemId: item.id,
        createdAt: now,
      ),
    );
    _reloadDecryptedState();
    await syncAutofillIndexIfEnabled();
    notifyListeners();
    scheduleBackgroundSync();
  }

  void recordCopyEvent(VaultItem item, String fieldLabel) {
    final db = _db;
    if (db == null || !db.isUnlocked) return;
    db.logActivity(
      ActivityEntry(
        id: _uuid.v4(),
        title: item.name,
        action: '$fieldLabel copied',
        itemId: item.id,
        createdAt: DateTime.now().toUtc(),
      ),
    );
    _reloadDecryptedState();
    notifyListeners();
  }

  void markAllNotificationsRead() {
    _notifications =
        _notifications.map((n) => n.copyWith(isUnread: false)).toList();
    notifyListeners();
  }

  VaultHealthSummary computeHealth({DateTime? now}) {
    final logins = _items.whereType<LoginItem>().toList();
    if (logins.isEmpty) {
      return const VaultHealthSummary(
        score: 100,
        strongCount: 0,
        attentionCount: 0,
        weakItems: <LoginItem>[],
        reusedGroups: <List<LoginItem>>[],
      );
    }

    final referenceNow = (now ?? DateTime.now()).toUtc();
    final weak = <LoginItem>[];
    final stale = <LoginItem>[];
    final breached = <LoginItem>[];
    final breachCounts = <String, int>{};
    final byPassword = <String, List<LoginItem>>{};

    for (final login in logins) {
      final result = passwordGenerator.evaluateStrength(login.password);
      if (result.strength == PasswordStrength.weak ||
          login.password.length < 12) {
        weak.add(login);
      }
      if (referenceNow.difference(login.updatedAt.toUtc()).inDays > 180) {
        stale.add(login);
      }
      final hitCount = _hibpReport?.breachCountByLoginId[login.id] ?? 0;
      if (hitCount > 0) {
        breached.add(login);
        breachCounts[login.id] = hitCount;
      }
      if (login.password.isNotEmpty) {
        (byPassword[login.password] ??= <LoginItem>[]).add(login);
      }
    }

    final reusedGroups =
        byPassword.values.where((group) => group.length > 1).toList();
    final reusedCount = reusedGroups.fold<int>(0, (sum, g) => sum + g.length);
    final attentionSet = <String>{
      ...weak.map((e) => e.id),
      ...stale.map((e) => e.id),
      ...breached.map((e) => e.id),
      for (final g in reusedGroups) ...g.map((e) => e.id),
    };
    final strongCount = logins.length - attentionSet.length;

    final penalty = weak.length * 12 +
        reusedCount * 8 +
        stale.length * 5 +
        breached.length * 20;
    final score = (100 - penalty).clamp(0, 100);

    return VaultHealthSummary(
      score: score,
      strongCount: strongCount < 0 ? 0 : strongCount,
      attentionCount: attentionSet.length,
      weakItems: weak,
      reusedGroups: reusedGroups,
      staleItems: stale,
      breachedItems: breached,
      breachCounts: breachCounts,
    );
  }

  /// Runs an on-demand k-anonymity HIBP password breach check across all
  /// decrypted login items. Only 5-char SHA-1 hex prefixes leave the device.
  Future<HibpBreachReport?> runBreachCheck() async {
    final db = _requireUnlockedDb();
    if (_isCheckingBreaches) return _hibpReport;

    final logins = _items.whereType<LoginItem>().toList();
    _isCheckingBreaches = true;
    _breachError = null;
    _breachProgressCurrent = 0;
    _breachProgressTotal = 0;
    notifyListeners();

    try {
      final report = await _hibpClient.checkLogins(
        logins,
        onProgress: (completed, total) {
          _breachProgressCurrent = completed;
          _breachProgressTotal = total;
          notifyListeners();
        },
      );
      _hibpReport = report;
      db.logActivity(
        ActivityEntry(
          id: _uuid.v4(),
          title: 'Security center',
          action: report.compromisedCount == 0
              ? 'Breach check clear (${report.totalLoginsChecked} logins)'
              : 'Breach check found ${report.compromisedCount} exposed login(s)',
          createdAt: DateTime.now().toUtc(),
        ),
      );
      _reloadDecryptedState();
      return report;
    } on HttpExceptionWithStatus catch (e) {
      _breachError = e.message;
      return null;
    } catch (e) {
      _breachError = 'Breach check failed: $e';
      return null;
    } finally {
      _isCheckingBreaches = false;
      notifyListeners();
    }
  }

  /// Exports the unlocked vault as an encrypted `.arcana` backup JSON string.
  Future<String> exportEncryptedBackup(String passphrase) async {
    final db = _requireUnlockedDb();
    final jsonText = await _portability.exportEncryptedArchive(
      db: db,
      passphrase: passphrase,
    );
    db.logActivity(
      ActivityEntry(
        id: _uuid.v4(),
        title: 'Encrypted backup',
        action: 'Exported .arcana backup archive',
        createdAt: DateTime.now().toUtc(),
      ),
    );
    _reloadDecryptedState();
    notifyListeners();
    return jsonText;
  }

  /// Imports items and folders from an encrypted `.arcana` backup archive.
  Future<VaultImportResult> importEncryptedBackup({
    required String archiveJsonText,
    required String passphrase,
  }) async {
    final db = _requireUnlockedDb();
    final result = await _portability.importEncryptedArchive(
      db: db,
      archiveJsonText: archiveJsonText,
      passphrase: passphrase,
    );
    db.logActivity(
      ActivityEntry(
        id: _uuid.v4(),
        title: 'Encrypted backup',
        action:
            'Imported ${result.importedItems} item(s) from .arcana archive',
        createdAt: DateTime.now().toUtc(),
      ),
    );
    _reloadDecryptedState();
    await syncAutofillIndexIfEnabled();
    notifyListeners();
    scheduleBackgroundSync();
    return result;
  }

  /// Parses Chrome CSV, Bitwarden CSV/JSON, or 1Password CSV strictly in memory
  /// and encrypts imported logins directly into SQLCipher + SyncQueue.
  VaultImportResult importThirdPartyBackup({
    required VaultImportFormat format,
    required String rawContent,
  }) {
    final db = _requireUnlockedDb();
    final result = _portability.importThirdParty(
      db: db,
      format: format,
      rawContent: rawContent,
    );
    db.logActivity(
      ActivityEntry(
        id: _uuid.v4(),
        title: 'Vault import',
        action: 'Imported ${result.importedItems} item(s) via ${format.label}',
        createdAt: DateTime.now().toUtc(),
      ),
    );
    _reloadDecryptedState();
    unawaited(syncAutofillIndexIfEnabled());
    notifyListeners();
    scheduleBackgroundSync();
    return result;
  }

  VaultDatabase _requireUnlockedDb() {
    final db = _db;
    if (db == null || !db.isUnlocked) {
      throw StateError('Vault is locked.');
    }
    return db;
  }

  void _reloadDecryptedState() {
    final db = _db;
    if (db == null || !db.isUnlocked) return;
    _folders = db.listFolders();
    _items = db.listItems();
    _activities = db.listActivities();
    _pendingSyncCount = db.syncQueue.countPending();
  }

  void _seedInitialNotifications() {
    final count = _items.length;
    _notifications = <ArcanaNotification>[
      ArcanaNotification(
        id: 'notif-sync',
        title: isCloudLinked ? 'Cloud sync enabled' : 'Local vault encrypted',
        subtitle: isCloudLinked
            ? 'Zero-knowledge sync active via Cloudflare Workers'
            : 'SQLCipher + XChaCha20-Poly1305 active',
        body: isCloudLinked
            ? 'Your $count encrypted items sync seamlessly across linked devices.'
            : 'Your $count vault items are encrypted locally. Link Cloud Sync in Settings to sync across macOS and Android.',
        timestampLabel: 'Just now',
        actionLabel: 'View settings',
        icon: Icons.lock_outline_rounded,
        isUnread: true,
      ),
      const ArcanaNotification(
        id: 'notif-backup',
        title: 'Keep your recovery key safe',
        subtitle: 'Zero-knowledge guarantee',
        body:
            'Arcana cannot reset your master password without your offline 52-character recovery key.',
        timestampLabel: 'Today',
        actionLabel: 'Review security',
        icon: Icons.verified_user_outlined,
        isUnread: true,
      ),
    ];
  }

  static String _labelForType(VaultItemType type) => switch (type) {
        VaultItemType.login => 'Login',
        VaultItemType.card => 'Card',
        VaultItemType.identity => 'Identity',
        VaultItemType.secureNote => 'Secure note',
      };

  @override
  void dispose() {
    if (_ownsClipboardGuard) {
      clipboardGuard.dispose();
    }
    if (_ownsApiClient) {
      _apiClient.dispose();
    }
    if (_ownsHibpClient) {
      _hibpClient.dispose();
    }
    _db?.lock();
    super.dispose();
  }
}
