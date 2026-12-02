import 'package:fleaber/backend/supabase/fleaber_supabase_env.dart';

void main() {
  // positive
  final ok = resolveFleaberSupabaseEnv(
    fleaberEnv: 'production',
    envUrl: kFleaberProductionSupabaseUrl,
    envAnon: 'prod-anon-test-key',
    isReleaseBuild: true,
    allowStagingRelease: false,
    stagingUrl: kFleaberStagingSupabaseUrl,
    stagingAnonKey: 'staging-anon',
  );
  print('POS_OK ${ok.url}');

  // negative: bare release staging
  try {
    resolveFleaberSupabaseEnv(
      fleaberEnv: 'staging',
      envUrl: '',
      envAnon: '',
      isReleaseBuild: true,
      allowStagingRelease: false,
      stagingUrl: kFleaberStagingSupabaseUrl,
      stagingAnonKey: 'staging-anon',
    );
    print('NEG_BARE_FAIL_UNEXPECTED_PASS');
  } catch (e) {
    print('NEG_BARE_OK $e');
  }

  // negative: production with staging URL
  try {
    resolveFleaberSupabaseEnv(
      fleaberEnv: 'production',
      envUrl: kFleaberStagingSupabaseUrl,
      envAnon: 'x',
      isReleaseBuild: true,
      allowStagingRelease: false,
      stagingUrl: kFleaberStagingSupabaseUrl,
      stagingAnonKey: 'staging-anon',
    );
    print('NEG_STAGING_URL_UNEXPECTED_PASS');
  } catch (e) {
    print('NEG_STAGING_URL_OK $e');
  }

  // negative: production with other project
  try {
    resolveFleaberSupabaseEnv(
      fleaberEnv: 'production',
      envUrl: 'https://abcdefghijklmnop.supabase.co',
      envAnon: 'x',
      isReleaseBuild: true,
      allowStagingRelease: false,
      stagingUrl: kFleaberStagingSupabaseUrl,
      stagingAnonKey: 'staging-anon',
    );
    print('NEG_OTHER_URL_UNEXPECTED_PASS');
  } catch (e) {
    print('NEG_OTHER_URL_OK $e');
  }
}
