import 'package:supabase_flutter/supabase_flutter.dart' hide Provider;

export 'database/database.dart';

/// Compile-time overrides for delivery builds (APK / Hub).
/// Permanent gate (Mission 310): production delivery MUST pass
/// `--dart-define=FLEABER_SUPABASE_URL=https://bpmpkzwnrbmuqnhgdscf.supabase.co`
/// and matching anon key. Silent fallback to the test project is forbidden when
/// `FLEABER_ENV=production`.
const String _defineUrl = String.fromEnvironment('FLEABER_SUPABASE_URL');
const String _defineAnon = String.fromEnvironment('FLEABER_SUPABASE_ANON_KEY');
const String _defineEnv = String.fromEnvironment('FLEABER_ENV');

/// Local/dev-only defaults (test project). Never used when FLEABER_ENV=production.
const String _devDefaultUrl = 'https://fxdknzrqjenzqcvnwqqq.supabase.co';
const String _devDefaultAnon =
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImZ4ZGtuenJxamVuenFjdm53cXFxIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzY3ODA1NTgsImV4cCI6MjA5MjM1NjU1OH0.cmnPjM0YxNbT6RcSurFEnexzLaN6sJsQrjodCz2Wf5I';

const String _prodRef = 'bpmpkzwnrbmuqnhgdscf';

/// Pure resolver (testable). Delivery: pass [env]=production + explicit URL/anon.
String fleaberResolveSupabaseUrl({
  required String defineUrl,
  required String defineEnv,
  String devDefaultUrl = _devDefaultUrl,
  String prodRef = _prodRef,
}) {
  if (defineUrl.isNotEmpty) {
    return defineUrl;
  }
  if (defineEnv.toLowerCase() == 'production') {
    throw StateError(
      'FLEABER_ENV=production requires --dart-define=FLEABER_SUPABASE_URL '
      '(expected https://$prodRef.supabase.co). Silent test fallback refused.',
    );
  }
  return devDefaultUrl;
}

String fleaberResolveSupabaseAnonKey({
  required String defineAnon,
  required String defineUrl,
  required String defineEnv,
  String devDefaultAnon = _devDefaultAnon,
}) {
  if (defineAnon.isNotEmpty) {
    return defineAnon;
  }
  if (defineEnv.toLowerCase() == 'production' || defineUrl.isNotEmpty) {
    throw StateError(
      'FLEABER_SUPABASE_URL/FLEABER_ENV=production requires '
      '--dart-define=FLEABER_SUPABASE_ANON_KEY. Silent test anon refused.',
    );
  }
  return devDefaultAnon;
}

String _resolveSupabaseUrl() => fleaberResolveSupabaseUrl(
      defineUrl: _defineUrl,
      defineEnv: _defineEnv,
    );

String _resolveSupabaseAnonKey() => fleaberResolveSupabaseAnonKey(
      defineAnon: _defineAnon,
      defineUrl: _defineUrl,
      defineEnv: _defineEnv,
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
