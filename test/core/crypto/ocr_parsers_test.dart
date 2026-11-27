import 'package:arcana/core/crypto/ocr_parsers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OcrParsers payment card & identity extraction', () {
    test('validates Luhn checksum and rejects bad card numbers', () {
      expect(OcrParsers.isValidLuhn('4111111111111111'), isTrue);
      expect(OcrParsers.isValidLuhn('4111 1111 1111 1112'), isFalse);
      expect(OcrParsers.isValidLuhn('5500000000000004'), isTrue);
      expect(OcrParsers.isValidLuhn('12345'), isFalse);
    });

    test('parses payment card text including OCR glyph noise', () {
      const sample = '''
      CHASE SAPPHIRE
      4111 1111 1111 1111
      VALID THRU 12/28
      ADAM JAMES
      ''';

      final result = OcrParsers.parsePaymentCard(sample);
      expect(result.cardNumber, '4111111111111111');
      expect(result.expiryMonth, '12');
      expect(result.expiryYear, '28');
      expect(result.cardholderName, 'Adam James');
      expect(result.brand, 'Visa');

      // Handles common OCR O->0 confusion while still validating Luhn (15-digit Amex).
      const noisySample = '''
      AMEX GOLD
      37OO OOOOOO OOOO2
      EXP 08/2029
      JANE DOE
      ''';
      final noisy = OcrParsers.parsePaymentCard(noisySample);
      expect(noisy.cardNumber, '370000000000002');
      expect(noisy.brand, 'American Express');
      expect(noisy.expiryMonth, '08');
      expect(noisy.expiryYear, '29');
    });

    test('parses Passport TD3 MRZ lines locally', () {
      const passportSample = '''
      PASSPORT
      P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<
      L898902C36UTO7408122F1204159ZE184226B<<<<<10
      ''';

      final parsed = OcrParsers.parseIdentityDocument(passportSample);
      expect(parsed.documentType, 'Passport');
      expect(parsed.country, 'UTO');
      expect(parsed.nationality, 'UTO');
      expect(parsed.lastName, 'Eriksson');
      expect(parsed.firstName, 'Anna');
      expect(parsed.middleName, 'Maria');
      expect(parsed.documentNumber, 'L898902C3');
      expect(parsed.dateOfBirth, isNotNull);
    });

    test('parses visual identity labels when MRZ is absent', () {
      const visualId = '''
      NATIONAL IDENTITY CARD
      Given Names: Adam
      Surname: James
      Document No: ID-9928410
      Date of Birth: 14/05/1994
      Nationality: British
      ''';

      final parsed = OcrParsers.parseIdentityDocument(
        visualId,
        defaultDocumentType: 'National ID',
      );
      expect(parsed.documentType, 'National ID');
      expect(parsed.firstName, 'Adam');
      expect(parsed.lastName, 'James');
      expect(parsed.documentNumber, 'ID-9928410');
      expect(parsed.dateOfBirth, '14/05/1994');
      expect(parsed.nationality, 'British');
    });
  });
}
