import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

/// Supported HMAC hash algorithms for RFC 6238 TOTP.
enum TotpAlgorithm {
  sha1('SHA1'),
  sha256('SHA256'),
  sha512('SHA512');

  const TotpAlgorithm(this.wireValue);
  final String wireValue;

  static TotpAlgorithm parse(String? raw) {
    return switch (raw?.toUpperCase()) {
      'SHA256' => TotpAlgorithm.sha256,
      'SHA512' => TotpAlgorithm.sha512,
      _ => TotpAlgorithm.sha1,
    };
  }

  crypto.Hash get cryptoHash => switch (this) {
        TotpAlgorithm.sha1 => crypto.sha1,
        TotpAlgorithm.sha256 => crypto.sha256,
        TotpAlgorithm.sha512 => crypto.sha512,
      };
}

/// Parsed TOTP configuration from an `otpauth://totp/...` URI or Base32 secret.
final class TotpConfig {
  const TotpConfig({
    required this.secretBase32,
    this.issuer,
    this.accountName,
    this.algorithm = TotpAlgorithm.sha1,
    this.digits = 6,
    this.periodSeconds = 30,
  });

  final String secretBase32;
  final String? issuer;
  final String? accountName;
  final TotpAlgorithm algorithm;
  final int digits;
  final int periodSeconds;
}

/// RFC 6238 Time-Based One-Time Password generator and `otpauth://` URI parser.
final class TotpGenerator {
  const TotpGenerator();

  static const String _base32Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  /// Parses either a full `otpauth://totp/...` URI or a raw Base32 secret string.
  TotpConfig parseInput(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('TOTP secret cannot be empty.');
    }

    if (trimmed.toLowerCase().startsWith('otpauth://')) {
      final uri = Uri.parse(trimmed);
      if (uri.scheme.toLowerCase() != 'otpauth' ||
          uri.host.toLowerCase() != 'totp') {
        throw const FormatException('Only otpauth://totp/ URIs are supported.');
      }

      final secret = uri.queryParameters['secret'] ?? '';
      if (secret.trim().isEmpty) {
        throw const FormatException('Missing secret parameter in otpauth URI.');
      }
      // Validate Base32 immediately.
      final decoded = decodeBase32(secret);
      decoded.fillRange(0, decoded.length, 0);

      final rawLabel = Uri.decodeComponent(uri.path.replaceFirst('/', ''));
      String? labelIssuer;
      String? accountName;
      if (rawLabel.contains(':')) {
        final parts = rawLabel.split(':');
        labelIssuer = parts.first.trim();
        accountName = parts.sublist(1).join(':').trim();
      } else if (rawLabel.isNotEmpty) {
        accountName = rawLabel.trim();
      }

      final issuer = uri.queryParameters['issuer']?.trim() ?? labelIssuer;
      final algo = TotpAlgorithm.parse(uri.queryParameters['algorithm']);
      final digits = int.tryParse(uri.queryParameters['digits'] ?? '6') ?? 6;
      if (digits != 6 && digits != 8) {
        throw const FormatException('TOTP digits must be 6 or 8.');
      }
      final period = int.tryParse(uri.queryParameters['period'] ?? '30') ?? 30;
      if (period <= 0 || period > 300) {
        throw const FormatException('TOTP period must be between 1 and 300s.');
      }

      return TotpConfig(
        secretBase32: _normalizeBase32(secret),
        issuer: issuer?.isEmpty ?? true ? null : issuer,
        accountName: accountName?.isEmpty ?? true ? null : accountName,
        algorithm: algo,
        digits: digits,
        periodSeconds: period,
      );
    }

    final normalized = _normalizeBase32(trimmed);
    final decoded = decodeBase32(normalized);
    decoded.fillRange(0, decoded.length, 0);
    return TotpConfig(secretBase32: normalized);
  }

  /// Convenience check returning `null` if [rawInput] is not valid Base32/URI.
  TotpConfig? tryParse(String? rawInput) {
    if (rawInput == null || rawInput.trim().isEmpty) return null;
    try {
      return parseInput(rawInput);
    } catch (_) {
      return null;
    }
  }

  /// Generates a padded RFC 6238 code (`6` or `8` digits) for [now].
  String generateCode(TotpConfig config, {DateTime? now}) {
    final tsSeconds = (now ?? DateTime.now().toUtc()).millisecondsSinceEpoch ~/
        1000;
    final counter = tsSeconds ~/ config.periodSeconds;
    return generateHotp(
      secretBase32: config.secretBase32,
      counter: counter,
      digits: config.digits,
      algorithm: config.algorithm,
    );
  }

  /// Generates RFC 4226 / RFC 6238 OTP for an explicit [counter].
  String generateHotp({
    required String secretBase32,
    required int counter,
    int digits = 6,
    TotpAlgorithm algorithm = TotpAlgorithm.sha1,
  }) {
    final keyBytes = decodeBase32(secretBase32);
    try {
      final counterBytes = Uint8List(8);
      var c = counter;
      for (var i = 7; i >= 0; i--) {
        counterBytes[i] = c & 0xff;
        c >>= 8;
      }

      final hmac = crypto.Hmac(algorithm.cryptoHash, keyBytes);
      final digest = hmac.convert(counterBytes).bytes;
      final offset = digest.last & 0x0f;
      final binary = ((digest[offset] & 0x7f) << 24) |
          ((digest[offset + 1] & 0xff) << 16) |
          ((digest[offset + 2] & 0xff) << 8) |
          (digest[offset + 3] & 0xff);

      final modulo = digits == 8 ? 100000000 : 1000000;
      final otp = binary % modulo;
      return otp.toString().padLeft(digits, '0');
    } finally {
      keyBytes.fillRange(0, keyBytes.length, 0);
    }
  }

  /// Seconds remaining in the current TOTP window (`1..periodSeconds`).
  int remainingSeconds(TotpConfig config, {DateTime? now}) {
    final tsSeconds = (now ?? DateTime.now().toUtc()).millisecondsSinceEpoch ~/
        1000;
    final elapsed = tsSeconds % config.periodSeconds;
    return config.periodSeconds - elapsed;
  }

  /// Smooth fractional progress remaining in `(0.0..1.0]`.
  double remainingProgress(TotpConfig config, {DateTime? now}) {
    final ms = (now ?? DateTime.now().toUtc()).millisecondsSinceEpoch;
    final periodMs = config.periodSeconds * 1000;
    final elapsedMs = ms % periodMs;
    return ((periodMs - elapsedMs) / periodMs).clamp(0.0, 1.0);
  }

  /// Formats `123456` -> `123 456` or `12345678` -> `1234 5678`.
  static String formatGrouped(String code) {
    if (code.length == 6) {
      return '${code.substring(0, 3)} ${code.substring(3)}';
    }
    if (code.length == 8) {
      return '${code.substring(0, 4)} ${code.substring(4)}';
    }
    return code;
  }

  /// Decodes RFC 4648 Base32 into raw key bytes. Caller must zeroize returned buffer.
  Uint8List decodeBase32(String raw) {
    final cleaned = _normalizeBase32(raw);
    if (cleaned.isEmpty) {
      throw const FormatException('Base32 TOTP secret cannot be empty.');
    }

    final output = <int>[];
    var buffer = 0;
    var bitsLeft = 0;

    for (var i = 0; i < cleaned.length; i++) {
      final char = cleaned[i];
      if (char == '=') break;
      final val = _base32Alphabet.indexOf(char);
      if (val < 0) {
        throw FormatException('Invalid Base32 character "$char" in TOTP secret.');
      }
      buffer = (buffer << 5) | val;
      bitsLeft += 5;
      if (bitsLeft >= 8) {
        output.add((buffer >> (bitsLeft - 8)) & 0xff);
        bitsLeft -= 8;
      }
    }
    if (output.isEmpty) {
      throw const FormatException('Decoded TOTP secret cannot be empty.');
    }
    return Uint8List.fromList(output);
  }

  static String _normalizeBase32(String raw) =>
      raw.replaceAll(RegExp(r'[\s\-=]'), '').toUpperCase();
}
