import 'dart:typed_data';

import 'package:arcana/core/crypto/secure_buffer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SecureBuffer', () {
    test('wipe zeroes bytes, marks isWiped, and blocks subsequent reads', () {
      final raw = Uint8List.fromList([1, 2, 3, 4, 5, 6]);
      final buf = SecureBuffer.adopt(raw);

      expect(buf.isWiped, isFalse);
      expect(buf.length, 6);
      expect(buf.toString(), isNot(contains('1')));

      buf.wipe();
      expect(buf.isWiped, isTrue);
      expect(raw, everyElement(equals(0)));
      expect(() => buf.length, throwsStateError);
      expect(() => buf.copyBytes(), throwsStateError);
      expect(() => buf.runUnlocked((_) => null), throwsStateError);

      // Idempotent wipe does not throw
      buf.wipe();
    });

    test('fromList with wipeSource zeroes caller buffer', () {
      final source = Uint8List.fromList([42, 99, 128, 255]);
      final buf = SecureBuffer.fromList(source, wipeSource: true);

      expect(source, everyElement(equals(0)));
      expect(buf.copyBytes(), equals(Uint8List.fromList([42, 99, 128, 255])));
      buf.wipe();
    });

    test('constantTimeEquals compares content accurately', () {
      final a = SecureBuffer.fromList([10, 20, 30]);
      final b = SecureBuffer.fromList([10, 20, 30]);
      final c = SecureBuffer.fromList([10, 20, 31]);
      final d = SecureBuffer.fromList([10, 20]);

      expect(a.constantTimeEquals(b), isTrue);
      expect(a.constantTimeEquals(c), isFalse);
      expect(a.constantTimeEquals(d), isFalse);

      a.wipe();
      b.wipe();
      c.wipe();
      d.wipe();
    });
  });
}
