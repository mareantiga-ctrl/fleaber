import 'dart:convert';

/// Payload compacto para deep links Android (`intent://` parte `&` em extras).
///
/// Um único query param `fr` (base64url JSON) evita perder `access_token` /
/// `refresh_token` quando o browser MI/Chrome abre a app via Intent URI.
abstract final class FleaberAuthLinkPayload {
  static const queryKey = 'fr';

  /// Expande `?fr=...` (e mantém outros params) num [Uri] com query completa.
  static Uri expand(Uri uri) {
    final raw = (uri.queryParameters[queryKey] ?? '').trim();
    if (raw.isEmpty) return uri;

    try {
      final normalized = base64Url.normalize(raw);
      final json =
          jsonDecode(utf8.decode(base64Url.decode(normalized))) as Object?;
      if (json is! Map) return uri;

      final merged = <String, String>{
        ...uri.queryParameters,
      }..remove(queryKey);

      for (final e in json.entries) {
        final k = e.key.toString();
        final v = e.value;
        if (v == null) continue;
        final s = v.toString().trim();
        if (s.isEmpty) continue;
        merged[k] = s;
      }

      return uri.replace(queryParameters: merged, fragment: '');
    } catch (_) {
      return uri;
    }
  }

  /// Chaves presentes (sem valores) — seguro para logs.
  static List<String> safeKeys(Uri uri) {
    final expanded = expand(uri);
    return expanded.queryParameters.keys.toList()..sort();
  }
}
