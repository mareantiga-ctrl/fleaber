/// Resolução fail-safe de URL/anon Supabase (testável sem dart-defines reais).
///
/// Mission 310.2 — **SUPABASE PROD ONLY** (`bpmpkzwnrbmuqnhgdscf`), including debug.
/// Supabase TEST (`fxdknzrqjenzqcvnwqqq`) is refused in every path.
/// Stripe TEST ≠ Supabase TEST.
library;

const String kFleaberProdProjectRef = 'bpmpkzwnrbmuqnhgdscf';
const String kFleaberProductionProjectRef = kFleaberProdProjectRef;
const String kFleaberForbiddenTestProjectRef = 'fxdknzrqjenzqcvnwqqq';

/// Historical alias — kept so greps still find the TEST ref constant, but
/// resolvers must never *use* it as a default.
@Deprecated('Mission 310.2: Supabase TEST isolated — do not use as default')
const String kFleaberStagingProjectRef = kFleaberForbiddenTestProjectRef;

@Deprecated('Mission 310.2: Supabase TEST isolated — do not use as default')
const String kFleaberStagingSupabaseUrl =
    'https://fxdknzrqjenzqcvnwqqq.supabase.co';

const String kFleaberProdSupabaseUrl =
    'https://bpmpkzwnrbmuqnhgdscf.supabase.co';

/// Resultado resolvido ou erro legível (nunca fallback silencioso a TEST).
class FleaberSupabaseEnvResolved {
  const FleaberSupabaseEnvResolved({
    required this.envLabel,
    required this.url,
    required this.anonKey,
  });

  final String envLabel;
  final String url;
  final String anonKey;
}

class FleaberSupabaseEnvError implements Exception {
  FleaberSupabaseEnvError(this.message);
  final String message;
  @override
  String toString() => 'FleaberSupabaseEnvError: $message';
}

/// Resolve URL + anon. Fail-closed PROD only (Mission 310.2).
FleaberSupabaseEnvResolved resolveFleaberSupabaseEnv({
  required String fleaberEnv,
  required String envUrl,
  required String envAnon,
  required bool isReleaseBuild,
  @Deprecated('Removed 310.2 — staging/TEST release path deleted')
  bool allowStagingRelease = false,
  String prodUrl = kFleaberProdSupabaseUrl,
  String prodAnonKey = '',
  String prodProjectRef = kFleaberProdProjectRef,
  String forbiddenTestRef = kFleaberForbiddenTestProjectRef,
  // Legacy params kept for call-site compile; ignored / refused.
  @Deprecated('Removed 310.2') String stagingUrl = '',
  @Deprecated('Removed 310.2') String stagingAnonKey = '',
  @Deprecated('Removed 310.2') String stagingProjectRef = '',
}) {
  final env = fleaberEnv.trim().toLowerCase();
  final urlOverride = envUrl.trim();
  final anonOverride = envAnon.trim();

  if (allowStagingRelease) {
    throw FleaberSupabaseEnvError(
      'FLEABER_ALLOW_STAGING_RELEASE removido (Mission 310.2). '
      'Supabase TEST isolado — use production / $prodProjectRef.',
    );
  }

  if (env == 'staging') {
    throw FleaberSupabaseEnvError(
      'FLEABER_ENV=staging recusado (Mission 310.2). '
      'Supabase TEST ($forbiddenTestRef) isolado.',
    );
  }

  if (isReleaseBuild && env != 'production') {
    throw FleaberSupabaseEnvError(
      'Release build exige --dart-define=FLEABER_ENV=production '
      '(com FLEABER_SUPABASE_URL + FLEABER_SUPABASE_ANON_KEY). '
      'Default / staging / TEST bloqueados.',
    );
  }

  if (env.isNotEmpty && env != 'production') {
    throw FleaberSupabaseEnvError(
      'FLEABER_ENV inválido "$fleaberEnv". Use production only (Mission 310.2).',
    );
  }

  final url = urlOverride.isNotEmpty ? urlOverride : prodUrl;
  final anon = anonOverride.isNotEmpty ? anonOverride : prodAnonKey;

  if (url.toLowerCase().contains(forbiddenTestRef)) {
    throw FleaberSupabaseEnvError(
      'Recusado: URL aponta para Supabase TEST ($forbiddenTestRef). '
      'Fail-closed PROD only ($prodProjectRef).',
    );
  }

  if (env == 'production' || isReleaseBuild) {
    if (urlOverride.isEmpty) {
      throw FleaberSupabaseEnvError(
        'FLEABER_ENV=production exige FLEABER_SUPABASE_URL '
        '(não usar TEST por omissão).',
      );
    }
    if (anonOverride.isEmpty) {
      throw FleaberSupabaseEnvError(
        'FLEABER_ENV=production exige FLEABER_SUPABASE_ANON_KEY.',
      );
    }
  }

  if (!url.toLowerCase().contains(prodProjectRef)) {
    throw FleaberSupabaseEnvError(
      'URL must contain authorized PROD ref $prodProjectRef.',
    );
  }
  if (anon.isEmpty) {
    throw FleaberSupabaseEnvError(
      'Anon key em falta — silent TEST anon recusado (Mission 310.2).',
    );
  }

  return FleaberSupabaseEnvResolved(
    envLabel: 'production',
    url: url,
    anonKey: anon,
  );
}
