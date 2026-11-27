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
import '../core/storage/sqlcipher_db.dart';
import '../core/storage/vault_models.dart';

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

/// Summary of vault security posture derived locally from decrypted items.
final class VaultHealthSummary {
  const VaultHealthSummary({
    required this.score,
    required this.strongCount,
    required this.attentionCount,
    required this.weakItems,
    required this.reusedGroups,
  });

  final int score;
  final int strongCount;
  final int attentionCount;
  final List<LoginItem> weakItems;
  final List<List<LoginItem>> reusedGroups;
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

/// Application state controller coordinating Phase 1 cryptography, SQLCipher
/// storage, and Phase 2 Flutter UI flows.
final class VaultController extends ChangeNotifier {
  VaultController({
    Argon2idParams kdfParams = Argon2idParams.production,
    Future<String> Function()? storageDirProvider,
    Uuid? uuid,
  }) : this._(
          kdfParams,
          storageDirProvider ?? _defaultStorageDir,
          uuid ?? const Uuid(),
          Argon2idKdf(),
          AeadCipher(),
          PasswordGenerator(),
        );

  VaultController._(
    this._kdfParams,
    this._storageDirProvider,
    this._uuid,
    this._kdf,
    this._cipher,
    this.passwordGenerator,
  ) {
    _keyHierarchy = KeyHierarchy(kdf: _kdf, cipher: _cipher);
  }

  /// Fast test configuration so widget tests run Argon2id in milliseconds.
  factory VaultController.forTesting({required String storageDirPath}) {
    return VaultController(
      kdfParams: Argon2idParams.fastForTest,
      storageDirProvider: () async => storageDirPath,
    );
  }

  final Argon2idParams _kdfParams;
  final Future<String> Function() _storageDirProvider;
  final Uuid _uuid;
  final Argon2idKdf _kdf;
  final AeadCipher _cipher;
  late final KeyHierarchy _keyHierarchy;
  final PasswordGenerator passwordGenerator;

  VaultDatabase? _db;
  VaultBootstrapEnvelope? _envelope;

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

  Future<String> _dbPath() async {
    final dir = await _storageDirProvider();
    return p.join(dir, 'arcana_vault.db');
  }

  /// Checks whether a local vault already exists and advances from Splash.
  Future<void> initialize({bool skipSplashDelay = false}) async {
    if (!skipSplashDelay) {
      await Future<void>.delayed(const Duration(milliseconds: 900));
    }
    final file = await _envelopeFile();
    if (file.existsSync()) {
      final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      _envelope = VaultBootstrapEnvelope.fromJson(raw);
      _stage = VaultAuthStage.auth;
    } else {
      _envelope = null;
      _stage = VaultAuthStage.onboarding;
    }
    notifyListeners();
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
        _reloadDecryptedState();
        if (_notifications.isEmpty) {
          _seedInitialNotifications();
        }
        _stage = VaultAuthStage.unlocked;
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
          _reloadDecryptedState();
          _stage = VaultAuthStage.unlocked;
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
    _folders = const <Folder>[];
    _items = const <VaultItem>[];
    _activities = const <ActivityEntry>[];
    _lastError = null;
    _stage = _envelope == null ? VaultAuthStage.onboarding : VaultAuthStage.auth;
    notifyListeners();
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
    notifyListeners();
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
    notifyListeners();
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

  VaultHealthSummary computeHealth() {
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

    final weak = <LoginItem>[];
    final byPassword = <String, List<LoginItem>>{};
    var strongCount = 0;

    for (final login in logins) {
      final result = passwordGenerator.evaluateStrength(login.password);
      if (result.strength == PasswordStrength.weak ||
          login.password.length < 12) {
        weak.add(login);
      } else {
        strongCount++;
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
      for (final g in reusedGroups) ...g.map((e) => e.id),
    };

    final penalty = weak.length * 12 + reusedCount * 8;
    final score = (100 - penalty).clamp(10, 100);

    return VaultHealthSummary(
      score: score,
      strongCount: strongCount,
      attentionCount: attentionSet.length,
      weakItems: weak,
      reusedGroups: reusedGroups,
    );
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
  }

  void _seedInitialNotifications() {
    final count = _items.length;
    _notifications = <ArcanaNotification>[
      ArcanaNotification(
        id: 'notif-sync',
        title: 'Local vault encrypted',
        subtitle: 'SQLCipher + XChaCha20-Poly1305 active',
        body:
            'Your $count vault items are encrypted locally. Cloud sync activates in Phase 4.',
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
    _db?.lock();
    super.dispose();
  }
}
