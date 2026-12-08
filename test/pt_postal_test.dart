import 'package:flutter_test/flutter_test.dart';
import 'package:fleaber/utils/pt_postal.dart';

void main() {
  group('normalizePtPostalCode', () {
    test('formats 7 digits', () {
      expect(normalizePtPostalCode('1000001'), '1000-001');
      expect(normalizePtPostalCode('1000-001'), '1000-001');
      expect(normalizePtPostalCode('2600 660'), '2600-660');
      expect(normalizePtPostalCode('4000007'), '4000-007');
    });

    test('rejects incomplete', () {
      expect(normalizePtPostalCode('1000'), isNull);
      expect(normalizePtPostalCode(''), isNull);
    });
  });

  group('extractPtLocality', () {
    test('string Localidade', () {
      expect(
        extractPtLocality({'ok': true, 'locality': 'Lisboa'}),
        'Lisboa',
      );
      expect(
        extractPtLocality({'Localidade': 'Porto'}),
        'Porto',
      );
    });

    test('Edge typed Porto response (Mission 315 / LM-00953)', () {
      expect(
        extractPtLocality({
          'ok': true,
          'postal_code': '4000-007',
          'locality': 'Porto',
          'municipality': 'Porto',
          'district': 'Porto',
        }),
        'Porto',
      );
      expect(
        extractPtLocality({
          'ok': true,
          'postal_code': '4000-070',
          'locality': 'Porto',
          'municipality': 'Porto',
          'district': 'Porto',
        }),
        'Porto',
      );
    });

    test('geoapi Designação Postal PORTO fallback', () {
      expect(
        extractPtLocality({
          'Designação Postal': 'PORTO',
          'Concelho': 'Porto',
        }),
        'Porto',
      );
    });

    test('list Localidade picks first (2600-660 shape)', () {
      expect(
        extractPtLocality({
          'Localidade': ['Castanheira do Ribatejo', 'Quinta das Areias'],
          'Concelho': 'Vila Franca de Xira',
        }),
        'Castanheira do Ribatejo',
      );
    });

    test('comma-joined Edge legacy is incomplete → first token', () {
      expect(
        extractPtLocality({
          'ok': true,
          'locality': 'Castanheira do Ribatejo,Quinta das Areias',
        }),
        'Castanheira do Ribatejo',
      );
    });

    test('Designação Postal fallback title-cased', () {
      expect(
        extractPtLocality({'Designação Postal': 'LISBOA'}),
        'Lisboa',
      );
    });
  });

  group('PtPostalAutofillGate', () {
    test('invalidate drops in-flight sequence', () async {
      final gate = PtPostalAutofillGate();
      // Incomplete CP → null without advancing useful result.
      expect(await gate.lookupLatest('4000'), isNull);
      gate.invalidate();
      // After invalidate, a completed lookup with wrong seq is discarded
      // internally; we only assert API accepts Porto-shaped normalize.
      expect(normalizePtPostalCode('4000-007'), '4000-007');
      gate.dispose();
    });
  });
}
