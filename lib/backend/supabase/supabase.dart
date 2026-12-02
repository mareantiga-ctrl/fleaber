import 'package:supabase_flutter/supabase_flutter.dart' hide Provider;

export 'database/database.dart';

/// Compile-time overrides for delivery builds (APK / Hub).
///
/// Mission 310.1 permanent gate — **SUPABASE PROD ONLY** for delivery:
/// `--dart-define=FLEABER_ENV=production`
/// `--dart-define=FLEABER_SUPABASE_URL=https://bpmpkzwnrbmuqnhgdscf.supabase.co`
/// `--dart-define=FLEABER_SUPABASE_ANON_KEY=…`
///
/// Stripe TEST / DPD QA may run **inside** PROD Supabase — that is not
/// Supabase TEST (`fxdknzrqjenzqcvnwqqq`), which is forbidden for delivery.
const String _defineUrl = String.fromEnvironment('FLEABER_SUPABASE_URL');
const String _defineAnon = String.fromEnvironment('FLEABER_SUPABASE_ANON_KEY');
const String _defineEnv = String.fromEnvironment('FLEABER_ENV');
const bool _allowStagingRelease = bool.fromEnvironment(
  'FLEABER_ALLOW_STAGING_RELEASE',
);
/// True for `flutter build --release` / profile product builds.
const bool _isProductBuild = bool.fromEnvironment('dart.vm.product');

const String _prodRef = 'bpmpkzwnrbmuqnhgdscf';
const String _forbiddenTestRef = 'fxdknzrqjenzqcvnwqqq';

/// Local/dev-only defaults (TEST project). Never used in product builds,
/// never used when FLEABER_ENV=production, never accepted as a production URL.
const String _devDefaultUrl = 'https://$_forbiddenTestRef.supabase.co';
const String _devDefaultAnon =
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImZ4ZGtuenJxamVuenFjdm53cXFxIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzY3ODA1NTgsImV4cCI6MjA5MjM1NjU1OH0.cmnPjM0YxNbT6RcSurFEnexzLaN6sJsQrjodCz2Wf5I';

void _refuseForbiddenTestUrl(String url, {required String context}) {
  if (url.toLowerCase().contains(_forbiddenTestRef)) {
    throw StateError(
      'Recusado ($context): URL aponta para Supabase TEST '
      '($_forbiddenTestRef). Delivery / production exige $_prodRef. '
      'Stripe TEST ≠ Supabase TEST.',
    );
  }
}

/// Pure resolver (testable). Delivery: pass [env]=production + explicit URL/anon.
String fleaberResolveSupabaseUrl({
  required String defineUrl,
  required String defineEnv,
  bool isProductBuild = false,
  bool allowStagingRelease = false,
  String devDefaultUrl = _devDefaultUrl,
  String prodRef = _prodRef,
  String forbiddenTestRef = _forbiddenTestRef,
}) {
  final env = defineEnv.trim().toLowerCase();
  final url = defineUrl.trim();

  if (isProductBuild) {
    final stagingOk = env == 'staging' && allowStagingRelease;
    final productionOk = env == 'production';
    if (!productionOk && !stagingOk) {
      throw StateError(
        'Product/release build exige --dart-define=FLEABER_ENV=production '
        '(com FLEABER_SUPABASE_URL + FLEABER_SUPABASE_ANON_KEY) '
        'ou FLEABER_ALLOW_STAGING_RELEASE=true com FLEABER_ENV=staging. '
        'Default silencioso para TEST em release está bloqueado.',
      );
    }
  }

  if (env == 'production') {
    if (url.isEmpty) {
      throw StateError(
        'FLEABER_ENV=production requires --dart-define=FLEABER_SUPABASE_URL '
        '(expected https://$prodRef.supabase.co). Silent test fallback refused.',
      );
    }
    _refuseForbiddenTestUrl(url, context: 'FLEABER_ENV=production');
    if (!url.toLowerCase().contains(prodRef)) {
      throw StateError(
        'FLEABER_ENV=production URL must contain authorized PROD ref $prodRef.',
      );
    }
    return url;
  }

  if (url.isNotEmpty) {
    if (env != 'staging' || !allowStagingRelease) {
      // Non-production explicit URL still must not smuggle TEST into product path
      // when someone sets URL without env=staging allow.
      if (isProductBuild) {
        _refuseForbiddenTestUrl(url, context: 'product build');
      }
    }
    return url;
  }

  // Debug/profile without defines: historical local default (TEST) — never product.
  return devDefaultUrl;
}

String fleaberResolveSupabaseAnonKey({
  required String defineAnon,
  required String defineUrl,
  required String defineEnv,
  bool isProductBuild = false,
  bool allowStagingRelease = false,
  String devDefaultAnon = _devDefaultAnon,
}) {
  final env = defineEnv.trim().toLowerCase();
  final anon = defineAnon.trim();
  final url = defineUrl.trim();

  if (env == 'production' ||
      (isProductBuild && !(env == 'staging' && allowStagingRelease))) {
    if (anon.isEmpty) {
      throw StateError(
        'FLEABER_SUPABASE_URL/FLEABER_ENV=production requires '
        '--dart-define=FLEABER_SUPABASE_ANON_KEY. Silent test anon refused.',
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
      'silent test anon refused.',
    );
  }
  return devDefaultAnon;
}

String _resolveSupabaseUrl() => fleaberResolveSupabaseUrl(
      defineUrl: _defineUrl,
      defineEnv: _defineEnv,
      isProductBuild: _isProductBuild,
      allowStagingRelease: _allowStagingRelease,
    );

String _resolveSupabaseAnonKey() => fleaberResolveSupabaseAnonKey(
      defineAnon: _defineAnon,
      defineUrl: _defineUrl,
      defineEnv: _defineEnv,
      isProductBuild: _isProductBuild,
      allowStagingRelease: _allowStagingRelease,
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
    if (_defineEnv.toLowerCase() == 'production' && !isProductionSupabase) {
      throw StateError(
        'FLEABER_ENV=production but URL is not $_prodRef — refusing init.',
      );
    }
    if (_kSupabaseUrl.toLowerCase().contains(_forbiddenTestRef) &&
        (_isProductBuild || _defineEnv.toLowerCase() == 'production')) {
      throw StateError(
        'Refusing init against Supabase TEST ($_forbiddenTestRef) '
        'in production/product build.',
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
