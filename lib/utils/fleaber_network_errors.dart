/// A3-281-F02 — mensagens de rede legíveis (sem SocketException / ClientException).
String fleaberHumanNetworkError(Object error, {String? fallback}) {
  final raw = error.toString();
  final lower = raw.toLowerCase();
  if (lower.contains('socketexception') ||
      lower.contains('clientexception') ||
      lower.contains('failed host lookup') ||
      lower.contains('network is unreachable') ||
      lower.contains('connection refused') ||
      lower.contains('connection reset') ||
      lower.contains('timed out') ||
      lower.contains('timeout') ||
      lower.contains('handshake') ||
      lower.contains('software caused connection abort')) {
    return 'Sem ligação à internet. Verifica a rede e tenta novamente.';
  }
  if (raw.length > 160 || raw.contains('Exception:') || raw.contains('Error:')) {
    return fallback ??
        'Não foi possível carregar. Tenta novamente dentro de momentos.';
  }
  return raw;
}

bool fleaberLooksLikeNetworkError(Object error) {
  final lower = error.toString().toLowerCase();
  return lower.contains('socketexception') ||
      lower.contains('clientexception') ||
      lower.contains('failed host lookup') ||
      lower.contains('network is unreachable');
}
