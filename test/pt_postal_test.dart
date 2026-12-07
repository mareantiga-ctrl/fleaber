import 'package:flutter_test/flutter_test.dart';
import 'package:fleaber/utils/pt_postal.dart';

void main() {
  group('normalizePtPostalCode', () {
    test('formats 7 digits', () {
      expect(normalizePtPostalCode('1000001'), '1000-001');
      expect(normalizePtPostalCode('1000-001'), '1000-001');
      expect(normalizePtPostalCode('2600 660'), '2600-660');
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
}
