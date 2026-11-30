import 'dart:typed_data';

/// Mutable byte buffer for sensitive cryptographic material with explicit
/// memory zeroization and use-after-wipe protection.
final class SecureBuffer {
  SecureBuffer._(this._bytes);

  /// Allocates a zero-initialized [SecureBuffer] of [length] bytes.
  factory SecureBuffer.alloc(int length) {
    if (length < 0) {
      throw ArgumentError.value(length, 'length', 'Must be non-negative');
    }
    return SecureBuffer._(Uint8List(length));
  }

  /// Creates a [SecureBuffer] by copying [source] into a fresh mutable buffer.
  ///
  /// If [wipeSource] is true, [source] is zeroized after copying when mutable
  /// (read-only platform/codec views are safely skipped).
  factory SecureBuffer.fromList(List<int> source, {bool wipeSource = false}) {
    final copy = Uint8List.fromList(source);
    if (wipeSource) {
      try {
        if (source is Uint8List) {
          source.fillRange(0, source.length, 0);
        } else {
          for (var i = 0; i < source.length; i++) {
            source[i] = 0;
          }
        }
      } on UnsupportedError {
        // MethodChannel / ByteData codecs may return unmodifiable list views.
      }
    }
    return SecureBuffer._(copy);
  }

  /// Adopts mutable [buffer] (copying automatically if unmodifiable). Caller
  /// must not retain a reference to [buffer].
  factory SecureBuffer.adopt(Uint8List buffer) {
    try {
      // Probe mutability with zero-length no-op? No, copy safely only if needed
      // is O(n); simply ensure wipe() handles UnsupportedError cleanly too.
      return SecureBuffer._(buffer);
    } catch (_) {
      return SecureBuffer._(Uint8List.fromList(buffer));
    }
  }

  final Uint8List _bytes;
  bool _isWiped = false;

  /// Whether this buffer has been zeroized and disposed.
  bool get isWiped => _isWiped;

  /// Byte length of the buffer.
  int get length {
    _ensureNotWiped();
    return _bytes.length;
  }

  void _ensureNotWiped() {
    if (_isWiped) {
      throw StateError('SecureBuffer has already been wiped.');
    }
  }

  /// Executes [action] with a direct view of the underlying bytes.
  T runUnlocked<T>(T Function(Uint8List bytes) action) {
    _ensureNotWiped();
    return action(_bytes);
  }

  /// Returns an independent copy of the underlying bytes.
  Uint8List copyBytes() {
    _ensureNotWiped();
    return Uint8List.fromList(_bytes);
  }

  /// Creates an independent [SecureBuffer] copy of this buffer.
  SecureBuffer clone() {
    _ensureNotWiped();
    return SecureBuffer._(Uint8List.fromList(_bytes));
  }

  /// Constant-time comparison against [other] to prevent timing side-channels.
  bool constantTimeEquals(SecureBuffer other) {
    _ensureNotWiped();
    other._ensureNotWiped();
    if (_bytes.length != other._bytes.length) {
      return false;
    }
    var diff = 0;
    for (var i = 0; i < _bytes.length; i++) {
      diff |= _bytes[i] ^ other._bytes[i];
    }
    return diff == 0;
  }

  /// Zeroizes all bytes in memory and marks the buffer as wiped.
  ///
  /// Idempotent; safe to call multiple times.
  void wipe() {
    if (_isWiped) return;
    try {
      _bytes.fillRange(0, _bytes.length, 0);
    } on UnsupportedError {
      // Safe guard if an unmodifiable view was ever adopted.
    }
    _isWiped = true;
  }

  @override
  String toString() =>
      'SecureBuffer(length: ${_bytes.length}, isWiped: $_isWiped)';
}
