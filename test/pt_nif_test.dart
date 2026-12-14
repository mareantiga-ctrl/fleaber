import 'package:flutter_test/flutter_test.dart';
import 'package:fleaber/utils/pt_nif.dart';
import 'package:fleaber/utils/fiscal_platform_policy.dart';

void main() {
  group('PtNif', () {
    test('accepts known-valid check digit pattern', () {
      expect(PtNif.isValidPt('123456789'), isTrue);
    });

    test('rejects bad check digit', () {
      expect(PtNif.isValidPt('123456780'), isFalse);
    });

    test('rejects short / non-digit', () {
      expect(PtNif.isValidPt('123'), isFalse);
      expect(PtNif.isValidPt('abcdefghi'), isFalse);
    });

    test('normalizePt strips punctuation', () {
      expect(PtNif.normalizePt('123 456 789'), '123456789');
      expect(PtNif.normalizePt('123.456.789'), '123456789');
    });

    test('L8 foreign alphanumeric + country', () {
      expect(PtNif.isValidForeign('ESB12345678', country: 'ES'), isTrue);
      expect(PtNif.isValidForeign('AB', country: 'FR'), isTrue);
      expect(PtNif.isValidForeign('!!', country: 'FR'), isFalse);
      expect(PtNif.isValidForeign('ESB123', country: 'PT'), isFalse);
      expect(
        PtNif.validationMessage('ESB12345678', required: true, country: 'ES'),
        isNull,
      );
    });
  });

  group('FiscalPlatformPolicy L6/L7', () {
    test('IVA included split does not raise gross', () {
      // Example Owner: 20 + 1.65 + 3.50 → proteção 165c + portes 350c
      final prot = FiscalPlatformPolicy.splitGrossCents(165);
      final post = FiscalPlatformPolicy.splitGrossCents(350);
      expect(prot.net + prot.iva, closeTo(1.65, 0.01));
      expect(post.net + post.iva, closeTo(3.50, 0.01));
      final lines = FiscalPlatformPolicy.platformInvoiceLines(
        protectionCents: 165,
        postageCents: 350,
        platformDpdPostage: true,
      );
      expect(lines.length, 2);
      final hand = FiscalPlatformPolicy.platformInvoiceLines(
        protectionCents: 165,
        postageCents: 350,
        platformDpdPostage: false,
      );
      expect(hand.length, 1);
      expect(hand.first['code'], 'protecao_fleaber');
    });
  });
}
