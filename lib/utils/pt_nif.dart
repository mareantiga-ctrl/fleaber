/// Validação NIF/NIPC português (9 dígitos + check digit).
/// País ≠ PT: só comprimento mínimo — ver DECISIONS_MASTER L8.
abstract final class PtNif {
  static final _digitsOnly = RegExp(r'^\d{9}$');

  /// Normaliza (remove espaços e pontuação).
  static String normalize(String? raw) {
    final s = (raw ?? '').trim().replaceAll(RegExp(r'[\s.\-/]'), '');
    return s;
  }

  /// true se NIF PT válido (módulo 11).
  static bool isValidPt(String? raw) {
    final n = normalize(raw);
    if (!_digitsOnly.hasMatch(n)) return false;
    // NIFs conhecidos inválidos / reservados comuns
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

  /// Mensagem PT-PT ou null se OK / vazio.
  static String? validationMessage(String? raw, {required bool required}) {
    final n = normalize(raw);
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
}
