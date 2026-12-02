import 'package:supabase_flutter/supabase_flutter.dart' hide Provider;

export 'database/database.dart';

/// Compile-time overrides for delivery builds (APK / Hub).
///
/// Mission 310.2 — **SUPABASE PROD ONLY** (fail-closed, including debug):
/// `--dart-define=FLEABER_ENV=production`
/// `--dart-define=FLEABER_SUPABASE_URL=https://bpmpkzwnrbmuqnhgdscf.supabase.co`
/// `--dart-define=FLEABER_SUPABASE_ANON_KEY=…`
///
/// Supabase TEST (`fxdknzrqjenzqcvnwqqq`) is **forbidden** in every build path
/// (debug / profile / release). Stripe TEST / DPD QA may run **inside** PROD —
/// that is not Supabase TEST.
const String _defineUrl = String.fromEnvironment('FLEABER_SUPABASE_URL');
const String _defineAnon = String.fromEnvironment('FLEABER_SUPABASE_ANON_KEY');
const String _defineEnv = String.fromEnvironment('FLEABER_ENV');

/// True for `flutter build --release` / profile product builds.
const bool _isProductBuild = bool.fromEnvironment('dart.vm.product');

const String _prodRef = 'bpmpkzwnrbmuqnhgdscf';
const String _forbiddenTestRef = 'fxdknzrqjenzqcvnwqqq';

/// Fail-closed defaults = PROD only (anon JWT is public by design).
const String _prodDefaultUrl = 'https://$_prodRef.supabase.co';
const String _prodDefaultAnon = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImJwbXBrenducmJtdXFuaGdkc2NmIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODkzNjg2NjQsImV4cCI6MjEwNDk0NDY2NH0.8HBa82bp2VboaGA1IAlY5zr5Fl8CdtRgOMj8LJtNF68';

void _refuseForbiddenTestUrl(String url, {required String context}) {
  if (url.toLowerCase().contains(_forbiddenTestRef)) {
    throw StateError(
      'Recusado ($context): URL aponta para Supabase TEST '
      '($_forbiddenTestRef). Fail-closed PROD only ($_prodRef). '
      'Stripe TEST ≠ Supabase TEST.',
    );
  }
}

/// Pure resolver (testable). Never returns / accepts Supabase TEST.
String fleaberResolveSupabaseUrl({
  required String defineUrl,
  required String defineEnv,
  bool isProductBuild = false,
  String prodDefaultUrl = _prodDefaultUrl,
  String prodRef = _prodRef,
  String forbiddenTestRef = _forbiddenTestRef,
}) {
  final env = defineEnv.trim().toLowerCase();
  final url = defineUrl.trim();

  if (isProductBuild && env != 'production') {
    throw StateError(
      'Product/release build exige --dart-define=FLEABER_ENV=production '
      '(com FLEABER_SUPABASE_URL + FLEABER_SUPABASE_ANON_KEY apontando a '
      '$prodRef). Default / staging / TEST bloqueados (Mission 310.2).',
    );
  }

  if (env == 'staging') {
    throw StateError(
      'FLEABER_ENV=staging recusado (Mission 310.2). '
      'Supabase TEST ($forbiddenTestRef) isolado — use production / $prodRef.',
    );
  }

  final resolved = url.isEmpty ? prodDefaultUrl : url;
  _refuseForbiddenTestUrl(resolved, context: env.isEmpty ? 'default/debug' : env);

  if (env == 'production' || isProductBuild || url.isEmpty) {
    if (!resolved.toLowerCase().contains(prodRef)) {
      throw StateError(
        'URL must contain authorized PROD ref $prodRef '
        '(got refused / non-prod). Silent TEST fallback removed.',
      );
    }
  }

  return resolved;
}

String fleaberResolveSupabaseAnonKey({
  required String defineAnon,
  required String defineUrl,
  required String defineEnv,
  bool isProductBuild = false,
  String prodDefaultAnon = _prodDefaultAnon,
}) {
  final env = defineEnv.trim().toLowerCase();
  final anon = defineAnon.trim();
  final url = defineUrl.trim();

  if (env == 'staging') {
    throw StateError(
      'FLEABER_ENV=staging recusado (Mission 310.2) — anon TEST bloqueado.',
    );
  }

  if (env == 'production' || isProductBuild) {
    if (anon.isEmpty) {
      throw StateError(
        'FLEABER_ENV=production / product build requires '
        '--dart-define=FLEABER_SUPABASE_ANON_KEY. Silent TEST anon refused.',
      );
    }
    return anon;
  }

  if (anon.isNotEmpty) {
    return anon;
  }
  if (url.isNotEmpty) {
    throw StateError(
      'FLEABER_SUPABASE_URL set without FLEABER_SUPABASE_ANON_KEY — '
      'silent TEST anon refused.',
    );
  }
  // Debug without defines: PROD anon default (never TEST).
  return prodDefaultAnon;
}

String _resolveSupabaseUrl() => fleaberResolveSupabaseUrl(
      defineUrl: _defineUrl,
      defineEnv: _defineEnv,
      isProductBuild: _isProductBuild,
    );

String _resolveSupabaseAnonKey() => fleaberResolveSupabaseAnonKey(
      defineAnon: _defineAnon,
      defineUrl: _defineUrl,
      defineEnv: _defineEnv,
      isProductBuild: _isProductBuild,
    );

final String _kSupabaseUrl = _resolveSupabaseUrl();
final String _kSupabaseAnonKey = _resolveSupabaseAnonKey();

class SupaFlow {
  SupaFlow._();

  static SupaFlow? _instance;
  static SupaFlow get instance => _instance ??= SupaFlow._();

  final _supabase = Supabase.instance.client;
  static SupabaseClient get client => instance._supabase;

  static String get supabaseUrl => _kSupabaseUrl;
  static String get anonKey => _kSupabaseAnonKey;

  /// True when compile-time URL points at the authorized production project.
  static bool get isProductionSupabase =>
      _kSupabaseUrl.contains(_prodRef);

  static Future initialize() {
    if (_kSupabaseUrl.toLowerCase().contains(_forbiddenTestRef)) {
      throw StateError(
        'Refusing init against Supabase TEST ($_forbiddenTestRef) — '
        'Mission 310.2 fail-closed PROD only.',
      );
    }
    if (!isProductionSupabase) {
      throw StateError(
        'Refusing init: URL is not authorized PROD $_prodRef.',
      );
    }
    return Supabase.initialize(
      url: _kSupabaseUrl,
      headers: {
        'X-Client-Info': 'flutterflow',
      },
      anonKey: _kSupabaseAnonKey,
      debug: false,
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
        autoRefreshToken: true,
      ),
    );
  }
}
