/// Validação NIF/NIPC português (9 dígitos + check digit).
/// L8: país ≠ PT → alfanumérico + país obrigatório (sem check digit PT).
abstract final class PtNif {
  static final _digitsOnly = RegExp(r'^\d{9}$');
  static final _foreignTaxId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9.\-/]{1,31}$');

  /// Normaliza (remove espaços; mantém alfanumérico para estrangeiro).
  static String normalize(String? raw) {
    final s = (raw ?? '').trim().replaceAll(RegExp(r'\s+'), '');
    return s;
  }

  /// Normaliza NIF PT (remove pontuação).
  static String normalizePt(String? raw) {
    return (raw ?? '').trim().replaceAll(RegExp(r'[\s.\-/]'), '');
  }

  /// true se NIF PT válido (módulo 11).
  static bool isValidPt(String? raw) {
    final n = normalizePt(raw);
    if (!_digitsOnly.hasMatch(n)) return false;
    if (RegExp(r'^(\d)\1{8}$').hasMatch(n)) return false;
    final digits = n.split('').map(int.parse).toList();
    var sum = 0;
    for (var i = 0; i < 8; i++) {
      sum += digits[i] * (9 - i);
    }
    final mod = sum % 11;
    final check = mod < 2 ? 0 : 11 - mod;
    return check == digits[8];
  }

  /// L8 — tax ID estrangeiro: alfanumérico (2–32), país ISO ≠ PT.
  static bool isValidForeign(String? raw, {required String country}) {
    final c = country.trim().toUpperCase();
    if (c.isEmpty || c == 'PT') return false;
    final n = normalize(raw);
    return _foreignTaxId.hasMatch(n);
  }

  /// Mensagem PT-PT ou null se OK / vazio.
  static String? validationMessage(
    String? raw, {
    required bool required,
    String country = 'PT',
  }) {
    final c = country.trim().toUpperCase().isEmpty
        ? 'PT'
        : country.trim().toUpperCase();
    if (c == 'PT') {
      final n = normalizePt(raw);
      if (n.isEmpty) {
        return required ? 'Indica o NIF ou escolhe consumidor final.' : null;
      }
      if (!_digitsOnly.hasMatch(n)) {
        return 'O NIF português tem 9 dígitos.';
      }
      if (!isValidPt(n)) {
        return 'NIF inválido. Verifica os dígitos.';
      }
      return null;
    }
    final n = normalize(raw);
    if (n.isEmpty) {
      return required ? 'Indica o número de contribuinte e o país.' : null;
    }
    if (!isValidForeign(n, country: c)) {
      return 'Número de contribuinte inválido (usa letras/números).';
    }
    return null;
  }
}
