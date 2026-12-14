import 'package:flutter_test/flutter_test.dart';
import 'package:fleaber/utils/pt_nif.dart';

void main() {
  group('PtNif', () {
    test('accepts known-valid check digit pattern', () {
      // Synthetic valid: compute for 12345678 → check
      // 1*9+2*8+3*7+4*6+5*5+6*4+7*3+8*2 = 156 → 156%11=2 → check=9
      expect(PtNif.isValidPt('123456789'), isTrue);
    });

    test('rejects bad check digit', () {
      expect(PtNif.isValidPt('123456780'), isFalse);
    });

    test('rejects short / non-digit', () {
      expect(PtNif.isValidPt('123'), isFalse);
      expect(PtNif.isValidPt('abcdefghi'), isFalse);
    });

    test('normalize strips punctuation', () {
      expect(PtNif.normalize('123 456 789'), '123456789');
    });
  });
}
