/// Parsed fields extracted strictly on-device from a payment card scan.
final class CardOcrResult {
  const CardOcrResult({
    this.cardNumber,
    this.expiryMonth,
    this.expiryYear,
    this.cardholderName,
    this.brand,
  });

  final String? cardNumber;
  final String? expiryMonth;
  final String? expiryYear;
  final String? cardholderName;
  final String? brand;

  bool get hasAnyField =>
      cardNumber != null ||
      expiryMonth != null ||
      expiryYear != null ||
      cardholderName != null;
}

/// Parsed fields extracted strictly on-device from a Passport / National ID scan.
final class IdentityOcrResult {
  const IdentityOcrResult({
    required this.documentType,
    this.firstName,
    this.middleName,
    this.lastName,
    this.documentNumber,
    this.dateOfBirth,
    this.expiryDate,
    this.nationality,
    this.country,
  });

  final String documentType;
  final String? firstName;
  final String? middleName;
  final String? lastName;
  final String? documentNumber;
  final String? dateOfBirth;
  final String? expiryDate;
  final String? nationality;
  final String? country;

  bool get hasAnyField =>
      firstName != null ||
      lastName != null ||
      documentNumber != null ||
      dateOfBirth != null;
}

/// Pure-Dart parsers for payment cards (Luhn-validated) and passports /
/// national IDs (TD3/TD1 MRZ + visual label fallback).
abstract final class OcrParsers {
  static const Set<String> _cardNoiseTokens = <String>{
    'VISA',
    'MASTERCARD',
    'AMERICAN',
    'EXPRESS',
    'AMEX',
    'DISCOVER',
    'CREDIT',
    'DEBIT',
    'PLATINUM',
    'GOLD',
    'TITANIUM',
    'BUSINESS',
    'PREPAID',
    'VALID',
    'THRU',
    'FROM',
    'EXPIRES',
    'EXPIRY',
    'GOOD',
    'BANK',
    'CARD',
    'MEMBER',
    'SINCE',
    'CHASE',
    'SAPPHIRE',
    'CAPITAL',
    'REWARDS',
    'SIGNATURE',
    'WORLD',
    'ELITE',
    'RESERVE',
  };

  /// Validates a digit-only PAN using the Luhn checksum algorithm.
  static bool isValidLuhn(String rawDigits) {
    final digits = rawDigits.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 13 || digits.length > 19) return false;
    var sum = 0;
    var alternate = false;
    for (var i = digits.length - 1; i >= 0; i--) {
      var n = digits.codeUnitAt(i) - 48;
      if (alternate) {
        n *= 2;
        if (n > 9) n -= 9;
      }
      sum += n;
      alternate = !alternate;
    }
    return sum % 10 == 0;
  }

  /// Extracts Luhn-valid PAN, expiry (`MM` / `YY`), brand, and cardholder name.
  static CardOcrResult parsePaymentCard(String rawText) {
    final lines = rawText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    String? cardNumber;
    final panCandidateRegex = RegExp(r'[0-9OoIl][0-9OoIl\s\-]{11,25}[0-9OoIl]');
    for (final line in lines) {
      for (final match in panCandidateRegex.allMatches(line)) {
        final cleaned = match
            .group(0)!
            .replaceAll('O', '0')
            .replaceAll('o', '0')
            .replaceAll('I', '1')
            .replaceAll('l', '1')
            .replaceAll(RegExp(r'[\s\-]'), '');
        if (RegExp(r'^\d{13,19}$').hasMatch(cleaned) && isValidLuhn(cleaned)) {
          cardNumber = cleaned;
          break;
        }
      }
      if (cardNumber != null) break;
    }

    String? expiryMonth;
    String? expiryYear;
    final expiryRegex = RegExp(r'(0[1-9]|1[0-2])\s*[/\-]\s*(\d{2,4})');
    final prioritizedLines = <String>[
      ...lines.where(
        (l) => RegExp(r'(VALID|EXP|THRU|GOOD)', caseSensitive: false)
            .hasMatch(l),
      ),
      ...lines,
    ];
    for (final line in prioritizedLines) {
      final match = expiryRegex.firstMatch(line);
      if (match != null) {
        expiryMonth = match.group(1);
        final rawYear = match.group(2)!;
        expiryYear = rawYear.length == 4 ? rawYear.substring(2) : rawYear;
        break;
      }
    }

    String? cardholderName;
    final nameRegex = RegExp(r"^[A-Za-z][A-Za-z\s'\.\-]{3,36}$");
    for (final line in lines) {
      if (RegExp(r'\d').hasMatch(line)) continue;
      if (!nameRegex.hasMatch(line)) continue;
      final words = line
          .toUpperCase()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      if (words.length < 2 || words.length > 4) continue;
      if (words.any(_cardNoiseTokens.contains)) continue;
      cardholderName = line
          .split(RegExp(r'\s+'))
          .map(
            (w) => w.isEmpty
                ? ''
                : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}',
          )
          .join(' ');
      break;
    }

    return CardOcrResult(
      cardNumber: cardNumber,
      expiryMonth: expiryMonth,
      expiryYear: expiryYear,
      cardholderName: cardholderName,
      brand: cardNumber != null ? detectCardBrand(cardNumber) : null,
    );
  }

  static String? detectCardBrand(String pan) {
    if (pan.startsWith('4')) return 'Visa';
    if (RegExp(r'^3[47]').hasMatch(pan)) return 'American Express';
    if (RegExp(r'^(5[1-5]|222[1-9]|22[3-9]\d|2[3-6]\d\d|27[01]\d|2720)')
        .hasMatch(pan)) {
      return 'Mastercard';
    }
    if (RegExp(r'^(6011|65)').hasMatch(pan)) return 'Discover';
    return null;
  }

  /// Parses Passport TD3 MRZ, National ID TD1 MRZ, or visual field labels.
  static IdentityOcrResult parseIdentityDocument(
    String rawText, {
    String defaultDocumentType = 'Passport',
  }) {
    final lines = rawText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final mrzLines = lines
        .map((l) => l.replaceAll(' ', '').toUpperCase())
        .where((l) => l.contains('<') && l.length >= 28)
        .toList();

    // Try TD3 Passport (2 lines of ~44 chars, line 1 starting with P)
    for (var i = 0; i + 1 < mrzLines.length; i++) {
      final l1 = mrzLines[i];
      final l2 = mrzLines[i + 1];
      if (l1.startsWith('P') && l1.length >= 40 && l2.length >= 28) {
        final issuingCountry = l1.length >= 5
            ? l1.substring(2, 5).replaceAll('<', '')
            : null;
        final nameBlock = l1.length > 5 ? l1.substring(5) : '';
        final (firstName, middleName, lastName) = _parseMrzNames(nameBlock);
        final docNum = l2.substring(0, 9).replaceAll('<', '');
        final nationality = l2.length >= 13
            ? l2.substring(10, 13).replaceAll('<', '')
            : null;
        final dobRaw = l2.length >= 19 ? l2.substring(13, 19) : '';
        final expRaw = l2.length >= 27 ? l2.substring(21, 27) : '';

        return IdentityOcrResult(
          documentType: 'Passport',
          firstName: firstName,
          middleName: middleName,
          lastName: lastName,
          documentNumber: docNum.isEmpty ? null : docNum,
          dateOfBirth: _formatMrzDate(dobRaw, isDob: true),
          expiryDate: _formatMrzDate(expRaw, isDob: false),
          nationality: nationality?.isEmpty ?? true ? null : nationality,
          country: issuingCountry?.isEmpty ?? true ? null : issuingCountry,
        );
      }
    }

    // Try TD1 National ID (3 lines of ~30 chars)
    for (var i = 0; i + 2 < mrzLines.length; i++) {
      final l1 = mrzLines[i];
      final l2 = mrzLines[i + 1];
      final l3 = mrzLines[i + 2];
      if ((l1.startsWith('I') || l1.startsWith('A') || l1.startsWith('C')) &&
          l1.length >= 28 &&
          l2.length >= 28 &&
          l3.contains('<')) {
        final country = l1.substring(2, 5).replaceAll('<', '');
        final docNum = l1.substring(5, 14).replaceAll('<', '');
        final dobRaw = l2.substring(0, 6);
        final expRaw = l2.substring(8, 14);
        final nationality = l2.substring(15, 18).replaceAll('<', '');
        final (firstName, middleName, lastName) = _parseMrzNames(l3);

        return IdentityOcrResult(
          documentType: 'National ID card',
          firstName: firstName,
          middleName: middleName,
          lastName: lastName,
          documentNumber: docNum.isEmpty ? null : docNum,
          dateOfBirth: _formatMrzDate(dobRaw, isDob: true),
          expiryDate: _formatMrzDate(expRaw, isDob: false),
          nationality: nationality.isEmpty ? null : nationality,
          country: country.isEmpty ? null : country,
        );
      }
    }

    // Visual label fallback for non-MRZ IDs / cards
    String? findLabelValue(List<RegExp> patterns) {
      for (var i = 0; i < lines.length; i++) {
        for (final pat in patterns) {
          final m = pat.firstMatch(lines[i]);
          if (m != null) {
            final inline = m.group(1)?.trim();
            if (inline != null && inline.isNotEmpty) return inline;
            if (i + 1 < lines.length) return lines[i + 1].trim();
          }
        }
      }
      return null;
    }

    final surname = findLabelValue([
      RegExp(r'^(?:SURNAME|LAST\s*NAME)\s*[:\-]?\s*(.*)$', caseSensitive: false),
    ]);
    final given = findLabelValue([
      RegExp(r'^(?:GIVEN\s*NAMES?|FIRST\s*NAME)\s*[:\-]?\s*(.*)$',
          caseSensitive: false),
    ]);
    final docNo = findLabelValue([
      RegExp(
          r'^(?:PASSPORT\s*NO\.?|DOCUMENT\s*NO\.?|ID\s*(?:NUMBER|NO\.?))\s*[:\-]?\s*(.*)$',
          caseSensitive: false),
    ]);
    final dob = findLabelValue([
      RegExp(r'^(?:DATE\s*OF\s*BIRTH|DOB)\s*[:\-]?\s*(.*)$',
          caseSensitive: false),
    ]);
    final nationality = findLabelValue([
      RegExp(r'^(?:NATIONALITY)\s*[:\-]?\s*(.*)$', caseSensitive: false),
    ]);
    final expiry = findLabelValue([
      RegExp(r'^(?:DATE\s*OF\s*EXPIRY|EXPIRY\s*DATE)\s*[:\-]?\s*(.*)$',
          caseSensitive: false),
    ]);

    return IdentityOcrResult(
      documentType: defaultDocumentType,
      firstName: _titleCase(given),
      lastName: _titleCase(surname),
      documentNumber: docNo,
      dateOfBirth: dob,
      expiryDate: expiry,
      nationality: _titleCase(nationality),
    );
  }

  static (String?, String?, String?) _parseMrzNames(String block) {
    final split = block.split('<<');
    final surname = _titleCase(split.first.replaceAll('<', ' ').trim());
    if (split.length < 2) {
      return (null, null, surname);
    }
    final givenParts = split
        .sublist(1)
        .join(' ')
        .replaceAll('<', ' ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .toList();
    if (givenParts.isEmpty) {
      return (null, null, surname);
    }
    final first = _titleCase(givenParts.first);
    final middle = givenParts.length > 1
        ? _titleCase(givenParts.sublist(1).join(' '))
        : null;
    return (first, middle, surname);
  }

  static String? _formatMrzDate(String yymmdd, {required bool isDob}) {
    if (!RegExp(r'^\d{6}$').hasMatch(yymmdd)) return null;
    final yy = int.parse(yymmdd.substring(0, 2));
    final mm = yymmdd.substring(2, 4);
    final dd = yymmdd.substring(4, 6);
    final currentYy = DateTime.now().toUtc().year % 100;
    final year = isDob
        ? (yy > currentYy ? 1900 + yy : 2000 + yy)
        : 2000 + yy;
    return '$year-$mm-$dd';
  }

  static String? _titleCase(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return raw
        .trim()
        .split(RegExp(r'\s+'))
        .map(
          (w) => w.isEmpty
              ? ''
              : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}',
        )
        .join(' ');
  }
}
