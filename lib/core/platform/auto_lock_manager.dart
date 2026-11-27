import 'dart:async';

import 'package:flutter/widgets.dart';

/// Configurable vault auto-lock timeout options exposed in Settings.
enum AutoLockTimeout {
  immediate(Duration.zero, 'Immediately when locked or backgrounded'),
  oneMinute(Duration(minutes: 1), 'After 1 minute'),
  fiveMinutes(Duration(minutes: 5), 'After 5 minutes'),
  fifteenMinutes(Duration(minutes: 15), 'After 15 minutes'),
  never(null, 'Never');

  const AutoLockTimeout(this.duration, this.label);

  final Duration? duration;
  final String label;

  static AutoLockTimeout fromStorageKey(String? raw) => switch (raw) {
        'immediate' => AutoLockTimeout.immediate,
        'oneMinute' => AutoLockTimeout.oneMinute,
        'fiveMinutes' => AutoLockTimeout.fiveMinutes,
        'fifteenMinutes' => AutoLockTimeout.fifteenMinutes,
        'never' => AutoLockTimeout.never,
        _ => AutoLockTimeout.fiveMinutes,
      };
}

/// Coordinates inactivity timers and OS app lifecycle events so the unlocked
/// vault locks automatically and purges keys/SQLCipher handles on timeout or
/// backgrounding.
final class AutoLockManager with WidgetsBindingObserver {
  AutoLockManager({
    required this.onLock,
    AutoLockTimeout initialTimeout = AutoLockTimeout.fiveMinutes,
    bool Function()? isUnlocked,
    DateTime Function()? nowProvider,
  })  : _timeout = initialTimeout,
        _isUnlocked = isUnlocked ?? (() => true),
        _now = nowProvider ?? DateTime.now;

  final VoidCallback onLock;
  final bool Function() _isUnlocked;
  final DateTime Function() _now;

  AutoLockTimeout _timeout;
  Timer? _inactivityTimer;
  DateTime? _backgroundedAt;
  bool _observing = false;

  AutoLockTimeout get timeout => _timeout;

  void start() {
    if (!_observing) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    }
    resetInactivityTimer();
  }

  void updateTimeout(AutoLockTimeout next) {
    _timeout = next;
    resetInactivityTimer();
  }

  /// Resets the inactivity countdown whenever user input or vault activity
  /// occurs while unlocked.
  void recordUserActivity() {
    resetInactivityTimer();
  }

  void resetInactivityTimer() {
    _inactivityTimer?.cancel();
    _inactivityTimer = null;

    if (!_isUnlocked()) return;
    final dur = _timeout.duration;
    if (dur == null || dur == Duration.zero) {
      // Immediate applies to backgrounding/sleep; in-session stays responsive
      // until the app loses visibility/backgrounds unless user locks manually.
      return;
    }
    _inactivityTimer = Timer(dur, () {
      if (_isUnlocked()) {
        onLock();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_isUnlocked()) {
      _backgroundedAt = null;
      return;
    }

    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        if (_timeout == AutoLockTimeout.immediate) {
          _inactivityTimer?.cancel();
          _inactivityTimer = null;
          onLock();
        } else {
          _backgroundedAt ??= _now();
        }
      case AppLifecycleState.inactive:
        if (_timeout == AutoLockTimeout.immediate) {
          _inactivityTimer?.cancel();
          _inactivityTimer = null;
          onLock();
        }
      case AppLifecycleState.detached:
        _inactivityTimer?.cancel();
        _inactivityTimer = null;
        onLock();
      case AppLifecycleState.resumed:
        final bg = _backgroundedAt;
        _backgroundedAt = null;
        final dur = _timeout.duration;
        if (bg != null && dur != null) {
          if (_now().difference(bg) >= dur) {
            onLock();
            return;
          }
        }
        resetInactivityTimer();
    }
  }

  void dispose() {
    _inactivityTimer?.cancel();
    _inactivityTimer = null;
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
      _observing = false;
    }
  }
}
