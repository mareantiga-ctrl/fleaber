import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Cliente HTTP mínimo para checks V0 em Supabase (sem Flutter).
class LiveOpsStagingClient {
  LiveOpsStagingClient({
    required this.url,
    required this.anonKey,
    required this.serviceRoleKey,
  });

  final String url;
  final String anonKey;
  final String serviceRoleKey;

  Map<String, String> get _serviceHeaders => {
        'apikey': serviceRoleKey,
        'Authorization': 'Bearer $serviceRoleKey',
        'Content-Type': 'application/json',
        'Prefer': 'return=representation',
      };

  Map<String, String> _userHeaders(String accessToken) => {
        'apikey': anonKey,
        'Authorization': 'Bearer $accessToken',
        'Content-Type': 'application/json',
        'Prefer': 'return=representation',
      };

  Future<String> userIdForAccessToken(String accessToken) async {
    final res = await http.get(
      Uri.parse('$url/auth/v1/user'),
      headers: {
        'apikey': anonKey,
        'Authorization': 'Bearer $accessToken',
      },
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException(
        'user ${res.statusCode}: ${res.body}',
      );
    }
    final map = jsonDecode(res.body) as Map<String, dynamic>;
    final id = map['id']?.toString() ?? '';
    if (id.isEmpty) {
      throw const HttpException('user: id em falta');
    }
    return id;
  }

  Future<String> signIn({
    required String email,
    required String password,
  }) async {
    final res = await http.post(
      Uri.parse('$url/auth/v1/token?grant_type=password'),
      headers: {
        'apikey': anonKey,
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'email': email, 'password': password}),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException(
        'signIn failed ${res.statusCode}: ${res.body}',
      );
    }
    final map = jsonDecode(res.body) as Map<String, dynamic>;
    final token = map['access_token']?.toString() ?? '';
    if (token.isEmpty) {
      throw const HttpException('signIn: access_token em falta');
    }
    return token;
  }

  Future<List<Map<String, dynamic>>> select(
    String table, {
    String? filter,
    int limit = 10,
  }) async {
    var path = '$url/rest/v1/$table?select=*';
    if (filter != null && filter.isNotEmpty) {
      path += '&$filter';
    }
    path += '&limit=$limit';
    final res = await http.get(Uri.parse(path), headers: _serviceHeaders);
    if (res.statusCode >= 400) {
      throw HttpException('select $table ${res.statusCode}: ${res.body}');
    }
    final list = jsonDecode(res.body);
    if (list is! List) return [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> insert(
    String table,
    Map<String, dynamic> row,
  ) async {
    final res = await http.post(
      Uri.parse('$url/rest/v1/$table'),
      headers: _serviceHeaders,
      body: jsonEncode(row),
    );
    if (res.statusCode >= 400) {
      throw HttpException('insert $table ${res.statusCode}: ${res.body}');
    }
    final body = jsonDecode(res.body);
    if (body is List && body.isNotEmpty) {
      return Map<String, dynamic>.from(body.first as Map);
    }
    if (body is Map) {
      return Map<String, dynamic>.from(body);
    }
    throw HttpException('insert $table: resposta inesperada');
  }

  Future<void> patch(
    String table,
    String filter,
    Map<String, dynamic> row,
  ) async {
    final res = await http.patch(
      Uri.parse('$url/rest/v1/$table?$filter'),
      headers: _serviceHeaders,
      body: jsonEncode(row),
    );
    if (res.statusCode >= 400) {
      throw HttpException('patch $table ${res.statusCode}: ${res.body}');
    }
  }

  Future<void> deleteWhere(String table, String filter) async {
    final res = await http.delete(
      Uri.parse('$url/rest/v1/$table?$filter'),
      headers: _serviceHeaders,
    );
    if (res.statusCode >= 400) {
      throw HttpException('delete $table ${res.statusCode}: ${res.body}');
    }
  }

  Future<List<Map<String, dynamic>>> selectAsUser(
    String table, {
    required String accessToken,
    String? filter,
    int limit = 100,
  }) async {
    var path = '$url/rest/v1/$table?select=*';
    if (filter != null && filter.isNotEmpty) {
      path += '&$filter';
    }
    path += '&limit=$limit';
    final res = await http.get(Uri.parse(path), headers: _userHeaders(accessToken));
    if (res.statusCode >= 400) {
      throw HttpException('selectAsUser $table ${res.statusCode}: ${res.body}');
    }
    final list = jsonDecode(res.body);
    if (list is! List) return [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> insertAsUser(
    String table,
    Map<String, dynamic> row, {
    required String accessToken,
  }) async {
    final res = await http.post(
      Uri.parse('$url/rest/v1/$table'),
      headers: _userHeaders(accessToken),
      body: jsonEncode(row),
    );
    if (res.statusCode >= 400) {
      throw HttpException('insertAsUser $table ${res.statusCode}: ${res.body}');
    }
    final body = jsonDecode(res.body);
    if (body is List && body.isNotEmpty) {
      return Map<String, dynamic>.from(body.first as Map);
    }
    if (body is Map) {
      return Map<String, dynamic>.from(body);
    }
    throw HttpException('insertAsUser $table: resposta inesperada');
  }

  Future<void> patchAsUser(
    String table,
    String filter,
    Map<String, dynamic> row, {
    required String accessToken,
  }) async {
    final res = await http.patch(
      Uri.parse('$url/rest/v1/$table?$filter'),
      headers: _userHeaders(accessToken),
      body: jsonEncode(row),
    );
    if (res.statusCode >= 400) {
      throw HttpException('patchAsUser $table ${res.statusCode}: ${res.body}');
    }
  }

  Future<void> deleteAsUser(
    String table,
    String filter, {
    required String accessToken,
  }) async {
    final res = await http.delete(
      Uri.parse('$url/rest/v1/$table?$filter'),
      headers: _userHeaders(accessToken),
    );
    if (res.statusCode >= 400) {
      throw HttpException('deleteAsUser $table ${res.statusCode}: ${res.body}');
    }
  }

  Future<int> countRows(
    String table, {
    String? filter,
    bool serviceRole = true,
    String? accessToken,
  }) async {
    var path = '$url/rest/v1/$table?select=id';
    if (filter != null && filter.isNotEmpty) {
      path += '&$filter';
    }
    final headers = serviceRole
        ? Map<String, String>.from(_serviceHeaders)
        : _userHeaders(accessToken!);
    headers['Prefer'] = 'count=exact';
    headers['Range'] = '0-0';
    final res = await http.head(Uri.parse(path), headers: headers);
    if (res.statusCode >= 400) {
      throw HttpException('count $table ${res.statusCode}: ${res.body}');
    }
    final range = res.headers['content-range'] ?? '';
    final slash = range.lastIndexOf('/');
    if (slash < 0) return 0;
    return int.tryParse(range.substring(slash + 1)) ?? 0;
  }

  Future<String> createAdminUser({
    required String email,
    required String password,
    Map<String, dynamic>? userMetadata,
  }) async {
    final res = await http.post(
      Uri.parse('$url/auth/v1/admin/users'),
      headers: _serviceHeaders,
      body: jsonEncode({
        'email': email,
        'password': password,
        'email_confirm': true,
        if (userMetadata != null) 'user_metadata': userMetadata,
      }),
    );
    if (res.statusCode >= 400) {
      throw HttpException('createAdminUser ${res.statusCode}: ${res.body}');
    }
    final map = jsonDecode(res.body) as Map<String, dynamic>;
    final id = map['id']?.toString() ?? '';
    if (id.isEmpty) {
      throw const HttpException('createAdminUser: id em falta');
    }
    return id;
  }

  Future<dynamic> rpc(
    String fn,
    Map<String, dynamic> params, {
    String? accessToken,
  }) async {
    final headers = accessToken == null
        ? _serviceHeaders
        : _userHeaders(accessToken);
    final res = await http.post(
      Uri.parse('$url/rest/v1/rpc/$fn'),
      headers: headers,
      body: jsonEncode(params),
    );
    if (res.statusCode >= 400) {
      throw HttpException('rpc $fn ${res.statusCode}: ${res.body}');
    }
    if (res.body.isEmpty) return null;
    return jsonDecode(res.body);
  }

  Future<http.Response> invokeEdge(
    String fn,
    Map<String, dynamic> body, {
    required String accessToken,
  }) async {
    return http.post(
      Uri.parse('$url/functions/v1/$fn'),
      headers: {
        'apikey': anonKey,
        'Authorization': 'Bearer $accessToken',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(body),
    );
  }
}

Map<String, String> loadLiveOpsStagingEnv([String? path]) {
  final forceProd = Platform.environment['FLEABER_FORCE_PROD'] == '1';
  final allowStagingOps =
      Platform.environment['FLEABER_ALLOW_STAGING_OPS'] == '1';
  if (forceProd && !allowStagingOps) {
    throw StateError(
      'Mission 310.1: FLEABER_FORCE_PROD=1 — recusado carregar '
      'live_ops_staging.env (Supabase TEST). Use tool/live_ops_production.env. '
      'Stripe TEST ≠ Supabase TEST.',
    );
  }

  final file = File(path ?? 'tool/live_ops_staging.env');
  if (!file.existsSync()) {
    throw StateError(
      'Ficheiro ${file.path} em falta. Mission 310.1: staging ops file was '
      'quarantined. Delivery uses PROD only. Archaeology requires '
      'FLEABER_ALLOW_STAGING_OPS=1 and a restored offline copy — never commit '
      'service_role. See tool/live_ops_staging_env.example.',
    );
  }
  final out = <String, String>{};
  for (final line in file.readAsLinesSync()) {
    final t = line.trim();
    if (t.isEmpty || t.startsWith('#')) continue;
    final i = t.indexOf('=');
    if (i < 1) continue;
    out[t.substring(0, i).trim()] = t.substring(i + 1).trim();
  }

  final url = out['SUPABASE_URL'] ?? '';
  const forbidden = 'fxdknzrqjenzqcvnwqqq';
  if (url.toLowerCase().contains(forbidden) && !allowStagingOps) {
    throw StateError(
      'Mission 310.1 fail-closed: $path aponta para Supabase TEST ($forbidden). '
      'Definir FLEABER_ALLOW_STAGING_OPS=1 só para arqueologia explícita. '
      'Delivery / FLEABER_FORCE_PROD → tool/live_ops_production.env '
      '(bpmpkzwnrbmuqnhgdscf).',
    );
  }
  return out;
}

/// Raiz do projeto: `https://xxx.supabase.co` (sem `/rest/v1`).
final RegExp _uuidRe = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

bool isUuid(String value) => _uuidRe.hasMatch(value.trim());

String normalizeSupabaseProjectUrl(String raw) {
  var u = raw.trim();
  if (u.isEmpty) return u;
  u = u.replaceAll(RegExp(r'/+$'), '');
  for (final suffix in ['/rest/v1', '/auth/v1', '/functions/v1']) {
    if (u.endsWith(suffix)) {
      u = u.substring(0, u.length - suffix.length);
      u = u.replaceAll(RegExp(r'/+$'), '');
    }
  }
  return u;
}

String envRequire(Map<String, String> env, String key) {
  final v = env[key]?.trim() ?? '';
  if (v.isEmpty) {
    throw StateError('Variável $key em falta em tool/live_ops_staging.env');
  }
  return v;
}

/// `https://abcdefgh.supabase.co` → `abcdefgh`
String supabaseProjectRefFromUrl(String projectUrl) {
  final u = normalizeSupabaseProjectUrl(projectUrl);
  final host = Uri.tryParse(u)?.host ?? '';
  if (host.endsWith('.supabase.co')) {
    return host.split('.').first;
  }
  return host;
}
