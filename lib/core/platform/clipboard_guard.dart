import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'biometric_channel.dart';

/// Status snapshot exposed to UI widgets when a secret has been copied.
final class ClipboardCopyStatus {
  const ClipboardCopyStatus({
    required this.label,
    required this.remainingSeconds,
    required this.totalSeconds,
  });

  final String label;
  final int remainingSeconds;
  final int totalSeconds;
}

/// Copies sensitive secrets with native concealed/sensitive flags (`NSPasteboard`
/// concealed/transient types on macOS, `ClipDescription.EXTRA_IS_SENSITIVE` on
/// Android API 33+) and clears the clipboard after TTL if unchanged.
final class ClipboardGuard extends ChangeNotifier {
  ClipboardGuard({
    MethodChannel? channel,
    Future<void> Function(String text)? fallbackCopyWriter,
    Future<String?> Function()? fallbackCopyReader,
  })  : _channel = channel ?? BiometricChannel.defaultChannel,
        _fallbackCopyWriter = fallbackCopyWriter ?? _defaultClipboardWrite,
        _fallbackCopyReader = fallbackCopyReader ?? _defaultClipboardRead;

  final MethodChannel _channel;
  final Future<void> Function(String text) _fallbackCopyWriter;
  final Future<String?> Function() _fallbackCopyReader;

  Timer? _clearTimer;
  Timer? _countdownTimer;
  ClipboardCopyStatus? _status;
  Uint8List? _lastCopiedDigest;

  ClipboardCopyStatus? get status => _status;

  static Future<void> _defaultClipboardWrite(String text) =>
      Clipboard.setData(ClipboardData(text: text));

  static Future<String?> _defaultClipboardRead() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    return data?.text;
  }

  /// Copies [secret] safely and schedules an automatic wipe after [ttlSeconds].
  ///
  /// When [ttlSeconds] <= 0, sensitive flags are still applied natively without
  /// scheduling a timed wipe.
  Future<void> copySecret({
    required String label,
    required String secret,
    int ttlSeconds = 30,
  }) async {
    _cancelTimers();
    _wipeLastDigest();

    final digest = _sha256Utf8(secret);
    _lastCopiedDigest = digest;

    var handledNatively = false;
    try {
      await _channel.invokeMethod<void>(
        'copySensitive',
        <String, Object?>{
          'secret': secret,
          'ttlSeconds': ttlSeconds,
        },
      );
      handledNatively = true;
    } on MissingPluginException {
      handledNatively = false;
    } on PlatformException {
      handledNatively = false;
    }

    if (!handledNatively) {
      await _fallbackCopyWriter(secret);
    }

    if (ttlSeconds > 0) {
      _status = ClipboardCopyStatus(
        label: label,
        remainingSeconds: ttlSeconds,
        totalSeconds: ttlSeconds,
      );
      notifyListeners();

      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        final current = _status;
        if (current == null) {
          timer.cancel();
          return;
        }
        final next = current.remainingSeconds - 1;
        if (next <= 0) {
          timer.cancel();
        } else {
          _status = ClipboardCopyStatus(
            label: current.label,
            remainingSeconds: next,
            totalSeconds: current.totalSeconds,
          );
          notifyListeners();
        }
      });

      _clearTimer = Timer(
        Duration(seconds: ttlSeconds),
        () => clearIfUnchanged(expectedDigest: digest),
      );
    } else {
      _status = null;
      notifyListeners();
    }
  }

  /// Clears the clipboard if it still contains the secret matching
  /// [expectedDigest] (or the last copied secret).
  Future<void> clearIfUnchanged({Uint8List? expectedDigest}) async {
    _cancelTimers();
    final target = expectedDigest ?? _lastCopiedDigest;
    if (target == null) {
      _status = null;
      notifyListeners();
      return;
    }

    var clearedNatively = false;
    try {
      await _channel.invokeMethod<void>('clearClipboardIfMatch');
      clearedNatively = true;
    } on MissingPluginException {
      clearedNatively = false;
    } on PlatformException {
      clearedNatively = false;
    }

    if (!clearedNatively) {
      final current = await _fallbackCopyReader();
      if (current != null && current.isNotEmpty) {
        final currentDigest = _sha256Utf8(current);
        final matches = _constantTimeEqual(currentDigest, target);
        currentDigest.fillRange(0, currentDigest.length, 0);
        if (matches) {
          await _fallbackCopyWriter('');
        }
      }
    }

    _wipeLastDigest();
    _status = null;
    notifyListeners();
  }

  Uint8List _sha256Utf8(String value) {
    final encoded = utf8.encode(value);
    final hash = sha256.convert(encoded).bytes;
    return Uint8List.fromList(hash);
  }

  bool _constantTimeEqual(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  void _cancelTimers() {
    _clearTimer?.cancel();
    _clearTimer = null;
    _countdownTimer?.cancel();
    _countdownTimer = null;
  }

  void _wipeLastDigest() {
    final d = _lastCopiedDigest;
    if (d != null) {
      d.fillRange(0, d.length, 0);
      _lastCopiedDigest = null;
    }
  }

  @override
  void dispose() {
    _cancelTimers();
    _wipeLastDigest();
    super.dispose();
  }
}
