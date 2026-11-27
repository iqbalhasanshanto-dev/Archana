import 'package:arcana/core/crypto/totp.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const totp = TotpGenerator();

  group('TotpGenerator RFC 6238 compliance', () {
    // RFC 6238 Appendix B test vectors ("1234567890..." ASCII secrets).
    const sha1SecretBase32 = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';
    const sha256SecretBase32 =
        'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZA====';
    const sha512SecretBase32 =
        'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNA=';

    test('matches RFC 6238 Appendix B SHA1 vectors', () {
      const cfg = TotpConfig(
        secretBase32: sha1SecretBase32,
        digits: 8,
        algorithm: TotpAlgorithm.sha1,
      );

      expect(
        totp.generateCode(
          cfg,
          now: DateTime.fromMillisecondsSinceEpoch(59 * 1000, isUtc: true),
        ),
        '94287082',
      );
      expect(
        totp.generateCode(
          cfg,
          now: DateTime.fromMillisecondsSinceEpoch(
            1111111109 * 1000,
            isUtc: true,
          ),
        ),
        '07081804',
      );
      expect(
        totp.generateCode(
          cfg,
          now: DateTime.fromMillisecondsSinceEpoch(
            1234567890 * 1000,
            isUtc: true,
          ),
        ),
        '89005924',
      );
    });

    test('matches RFC 6238 Appendix B SHA256 vectors', () {
      const cfg = TotpConfig(
        secretBase32: sha256SecretBase32,
        digits: 8,
        algorithm: TotpAlgorithm.sha256,
      );

      expect(
        totp.generateCode(
          cfg,
          now: DateTime.fromMillisecondsSinceEpoch(59 * 1000, isUtc: true),
        ),
        '46119246',
      );
      expect(
        totp.generateCode(
          cfg,
          now: DateTime.fromMillisecondsSinceEpoch(
            1234567890 * 1000,
            isUtc: true,
          ),
        ),
        '91819424',
      );
    });

    test('matches RFC 6238 Appendix B SHA512 vectors', () {
      const cfg = TotpConfig(
        secretBase32: sha512SecretBase32,
        digits: 8,
        algorithm: TotpAlgorithm.sha512,
      );

      expect(
        totp.generateCode(
          cfg,
          now: DateTime.fromMillisecondsSinceEpoch(59 * 1000, isUtc: true),
        ),
        '90693936',
      );
      expect(
        totp.generateCode(
          cfg,
          now: DateTime.fromMillisecondsSinceEpoch(
            1234567890 * 1000,
            isUtc: true,
          ),
        ),
        '93441116',
      );
    });

    test('parses otpauth URI and raw Base32 secrets with formatting', () {
      final uriCfg = totp.parseInput(
        'otpauth://totp/GitHub:adam@example.com?secret=jbsw%20y3dp%20ehpk3pxp&issuer=GitHub&algorithm=SHA256&digits=6&period=30',
      );
      expect(uriCfg.issuer, 'GitHub');
      expect(uriCfg.accountName, 'adam@example.com');
      expect(uriCfg.algorithm, TotpAlgorithm.sha256);
      expect(uriCfg.digits, 6);
      expect(uriCfg.periodSeconds, 30);

      final rawCfg = totp.parseInput('jbsw y3dp ehpk 3pxp');
      expect(rawCfg.secretBase32, 'JBSWY3DPEHPK3PXP');

      expect(TotpGenerator.formatGrouped('123456'), '123 456');
      expect(TotpGenerator.formatGrouped('12345678'), '1234 5678');
      expect(totp.tryParse('not*valid*base32'), isNull);
    });

    test('computes countdown seconds and progress accurately', () {
      const cfg = TotpConfig(secretBase32: 'JBSWY3DPEHPK3PXP');
      final t = DateTime.fromMillisecondsSinceEpoch(10 * 1000, isUtc: true);
      expect(totp.remainingSeconds(cfg, now: t), 20);
      expect(totp.remainingProgress(cfg, now: t), closeTo(20 / 30, 0.001));
    });
  });
}
