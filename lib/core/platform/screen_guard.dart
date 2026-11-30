import 'package:flutter/services.dart';

import 'biometric_channel.dart';

/// Controls native OS screen-capture & task-switcher thumbnail protection
/// (`WindowManager.LayoutParams.FLAG_SECURE` on Android and
/// `NSWindow.sharingType = .none` on macOS).
final class ScreenGuard {
  ScreenGuard({MethodChannel? channel})
      : _channel = channel ?? BiometricChannel.defaultChannel;

  final MethodChannel _channel;
  bool _isProtected = false;

  bool get isProtected => _isProtected;

  Future<void> setProtected(bool enabled) async {
    _isProtected = enabled;
    try {
      await _channel.invokeMethod<void>(
        'setScreenCaptureProtected',
        <String, Object?>{'protected': enabled},
      );
    } on MissingPluginException {
      // Safe no-op in tests or unsupported desktop hosts.
    } on PlatformException {
      // Non-fatal if window is not yet attached during early startup.
    }
  }
}
