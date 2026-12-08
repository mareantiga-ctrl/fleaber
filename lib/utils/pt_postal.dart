/// Código postal e localidades PT — validação + resolução (geoapi.pt via Edge).
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '/backend/supabase/supabase.dart';

final RegExp kPtPostalCodeRegex = RegExp(r'^\d{4}-\d{3}$');

const Duration _kPtPostalLookupTimeout = Duration(seconds: 8);

/// Normaliza entrada livre para `NNNN-NNN` quando possível.
String? normalizePtPostalCode(String? raw) {
  final digits = (raw ?? '').replaceAll(RegExp(r'\D'), '');
  if (digits.length != 7) return null;
  return '${digits.substring(0, 4)}-${digits.substring(4)}';
}

bool isValidPtPostalCode(String? raw) {
  final n = normalizePtPostalCode(raw) ?? (raw ?? '').trim();
  return kPtPostalCodeRegex.hasMatch(n);
}

class PtPostalLookupResult {
  const PtPostalLookupResult({
    required this.postalCode,
    required this.locality,
    this.municipality,
    this.district,
  });

  final String postalCode;
  final String locality;
  final String? municipality;
  final String? district;
}

/// Extrai localidade utilizável a partir da resposta Edge ou geoapi.pt crua.
///
/// Mission 313 / F-A3-303-CP-AUTOFILL: geoapi devolve `Localidade` como
/// **string** ou **lista** (ex. `2600-660`). Respostas Edge antigas juntavam
/// a lista com vírgulas — isso conta como autofill incompleto.
String? extractPtLocality(dynamic data) {
  if (data is! Map) return null;
  final map = Map<String, dynamic>.from(data);

  String? fromValue(dynamic raw) {
    if (raw == null) return null;
    if (raw is List) {
      for (final item in raw) {
        final s = item?.toString().trim() ?? '';
        if (s.isNotEmpty) return _firstLocalityToken(s);
      }
      return null;
    }
    final s = raw.toString().trim();
    if (s.isEmpty) return null;
    return _firstLocalityToken(s);
  }

  final fromLoc = fromValue(map['locality'] ?? map['Localidade'] ?? map['localidade']);
  if (fromLoc != null && fromLoc.isNotEmpty) return fromLoc;

  final fromMun = fromValue(map['municipality'] ?? map['municipio'] ?? map['Concelho']);
  if (fromMun != null && fromMun.isNotEmpty) return fromMun;

  final desig = fromValue(
    map['Designação Postal'] ??
        map['Designacao Postal'] ??
        map['designacao_postal'] ??
        map['postal_designation'],
  );
  if (desig != null && desig.isNotEmpty) return _titleCasePt(desig);
  return null;
}

String _firstLocalityToken(String raw) {
  // Edge antigo: "Castanheira do Ribatejo,Quinta das Areias"
  final comma = raw.split(',');
  if (comma.length > 1) {
    final first = comma.first.trim();
    if (first.isNotEmpty) return first;
  }
  return raw.trim();
}

String _titleCasePt(String raw) {
  final lower = raw.trim().toLowerCase();
  if (lower.isEmpty) return raw.trim();
  return lower.split(RegExp(r'\s+')).map((w) {
    if (w.isEmpty) return w;
    return '${w[0].toUpperCase()}${w.substring(1)}';
  }).join(' ');
}

PtPostalLookupResult? _parsePtPostalLookup(String postal, dynamic data) {
  if (data is! Map) return null;
  final map = Map<String, dynamic>.from(data);
  // Resposta Edge tipada.
  if (map.containsKey('ok') && map['ok'] != true) return null;
  final loc = extractPtLocality(map);
  if (loc == null || loc.isEmpty) return null;
  return PtPostalLookupResult(
    postalCode: postal,
    locality: loc,
    municipality: (map['municipality'] ?? map['Concelho'] ?? map['municipio'])
        ?.toString(),
    district: (map['district'] ?? map['Distrito'])?.toString(),
  );
}

Future<T> _withTimeout<T>(Future<T> future) {
  // Timeout throws; do not widen to T? (breaks release null-safety on .data/.body).
  return future.timeout(_kPtPostalLookupTimeout);
}

/// Normaliza payloads Edge/HTTP (Map ou JSON string).
dynamic _coerceLookupPayload(dynamic raw) {
  if (raw == null) return null;
  if (raw is Map) return raw;
  if (raw is String) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    try {
      return jsonDecode(s);
    } catch (_) {
      return null;
    }
  }
  return raw;
}

/// Resolve localidade a partir do CP (Edge `pt-postal-resolve` → geoapi.pt).
/// Não bloqueia moradas: se falhar, devolve null (utilizador pode escrever).
///
/// F-A3-3011-CP-AUTOFILL / Mission 313:
/// 1) `functions.invoke`
/// 2) HTTP Edge com JWT de sessão (ou anon)
/// 3) geoapi.pt directo (CORS `*`) — cobre Hub quando Edge falha/atrasa
///
/// Mission 315 / E87 Porto CP: invoke por vezes devolve body já-string no Hub
/// web; coerce antes de parse. Lookups concorrentes → [PtPostalAutofillGate].
Future<PtPostalLookupResult?> lookupPtPostal(String postalRaw) async {
  final postal = normalizePtPostalCode(postalRaw);
  if (postal == null) return null;

  try {
    final res = await _withTimeout(
      SupaFlow.client.functions.invoke(
        'pt-postal-resolve',
        body: {'postal_code': postal},
      ),
    );
    final parsed =
        _parsePtPostalLookup(postal, _coerceLookupPayload(res.data));
    if (parsed != null) return parsed;
  } catch (_) {}

  try {
    final base = SupaFlow.supabaseUrl.trim();
    final anon = SupaFlow.anonKey.trim();
    if (base.isEmpty || anon.isEmpty) {
      // Ainda tenta geoapi directo.
    } else {
      final sessionJwt =
          SupaFlow.client.auth.currentSession?.accessToken.trim() ?? '';
      final bearer = sessionJwt.isNotEmpty ? sessionJwt : anon;
      final uri = Uri.parse('$base/functions/v1/pt-postal-resolve');
      final httpRes = await _withTimeout(
        http.post(
          uri,
          headers: {
            'Authorization': 'Bearer $bearer',
            'apikey': anon,
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'postal_code': postal}),
        ),
      );
      if (httpRes.statusCode >= 200 && httpRes.statusCode < 300) {
        final decoded = jsonDecode(httpRes.body);
        final parsed = _parsePtPostalLookup(postal, decoded);
        if (parsed != null) return parsed;
      }
    }
  } catch (_) {}

  // Fallback estrutural: geoapi.pt (público, CORS *).
  try {
    final uri = Uri.parse('https://geoapi.pt/cp/$postal?json=1');
    final httpRes = await _withTimeout(
      http.get(uri, headers: const {'Accept': 'application/json'}),
    );
    if (httpRes.statusCode < 200 || httpRes.statusCode >= 300) return null;
    final decoded = jsonDecode(httpRes.body);
    return _parsePtPostalLookup(postal, decoded);
  } catch (_) {
    return null;
  }
}

/// Serializa autofill CP→localidade (Hub Definições / dados profissionais).
///
/// Mission 315 E87 «Porto CP não preenche localidade»:
/// - Normalizar `4000007`→`4000-007` dentro de `onChanged` reentra o handler.
/// - Lookups em voo sem token deixavam a localidade vazia ou stale.
/// Usar um gate por ecrã; descartar respostas fora de sequência.
class PtPostalAutofillGate {
  int _seq = 0;

  /// True enquanto o caller normaliza o CP no controller (ignorar reentrada).
  bool suppressNormalizeNotify = false;

  void dispose() {
    _seq++;
  }

  /// Incrementa a geração (ex. ao limpar localidade por mudança de CP).
  void invalidate() => _seq++;

  /// Lookup mais recente para [postalRaw]; `null` se stale / inválido / falha.
  Future<PtPostalLookupResult?> lookupLatest(String postalRaw) async {
    final postal = normalizePtPostalCode(postalRaw);
    if (postal == null) return null;
    final seq = ++_seq;
    final look = await lookupPtPostal(postal);
    if (seq != _seq) return null;
    return look;
  }
}

/// Sugestões de localidade (prefixo) — geoapi via Edge.
Future<List<String>> suggestPtLocalities(String query) async {
  final q = query.trim();
  if (q.length < 2) return const [];
  try {
    final res = await _withTimeout(
      SupaFlow.client.functions.invoke(
        'pt-postal-resolve',
        body: {'locality_query': q},
      ),
    );
    final data = res.data;
    if (data is! Map || data['ok'] != true) return const [];
    final raw = data['suggestions'];
    if (raw is! List) return const [];
    return raw
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .take(12)
        .toList();
  } catch (_) {
    return const [];
  }
}
