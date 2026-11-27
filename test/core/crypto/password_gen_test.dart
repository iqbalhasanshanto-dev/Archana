import 'package:arcana/core/crypto/password_gen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PasswordGenerator', () {
    final generator = PasswordGenerator();

    test('generates password of exact length with all enabled character classes',
        () {
      for (var i = 0; i < 20; i++) {
        final pw = generator.generatePassword(
          const PasswordOptions(
            length: 20,
            includeUppercase: true,
            includeLowercase: true,
            includeDigits: true,
            includeSymbols: true,
          ),
        );
        expect(pw.length, 20);
        expect(RegExp(r'[A-Z]').hasMatch(pw), isTrue);
        expect(RegExp(r'[a-z]').hasMatch(pw), isTrue);
        expect(RegExp(r'[0-9]').hasMatch(pw), isTrue);
        expect(RegExp(r'[^a-zA-Z0-9]').hasMatch(pw), isTrue);
      }
    });

    test('excludes ambiguous characters when requested', () {
      final pw = generator.generatePassword(
        const PasswordOptions(
          length: 64,
          excludeAmbiguous: true,
        ),
      );
      expect(pw.length, 64);
      expect(RegExp(r'[0Oo1lI]').hasMatch(pw), isFalse);
    });

    test('generates passphrases with configured word count and separator', () {
      final phrase = generator.generatePassphrase(
        const PassphraseOptions(
          wordCount: 6,
          separator: '.',
          capitalize: true,
          includeNumber: true,
        ),
      );
      final parts = phrase.split('.');
      expect(parts.length, 6);
      expect(parts.every((w) => RegExp(r'^[A-Z]').hasMatch(w)), isTrue);
      expect(RegExp(r'[0-9]').hasMatch(phrase), isTrue);
    });

    test('evaluates strength across weak, fair, strong, and veryStrong', () {
      expect(generator.evaluateStrength('abc123').strength, PasswordStrength.weak);
      expect(
        generator.evaluateStrength('aaaaaaaaaaaa').strength,
        PasswordStrength.weak,
      );
      expect(
        generator.evaluateStrength('abcdefghijkl').strength,
        PasswordStrength.fair,
      );
      expect(
        generator.evaluateStrength('Tr0ub4dor&3!xYz').strength,
        anyOf(PasswordStrength.strong, PasswordStrength.veryStrong),
      );
      final generated = generator.generatePassword(
        const PasswordOptions(length: 24),
      );
      final result = generator.evaluateStrength(generated);
      expect(result.strength, PasswordStrength.veryStrong);
      expect(result.label, 'EXCELLENT');
      expect(result.score, greaterThanOrEqualTo(90));
    });
  });
}
