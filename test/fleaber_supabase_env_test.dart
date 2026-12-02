import 'package:fleaber/backend/supabase/fleaber_supabase_env.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const prodUrl = 'https://bpmpkzwnrbmuqnhgdscf.supabase.co';
  const prodAnon = 'prod-anon-test-key';
  const testUrl = 'https://fxdknzrqjenzqcvnwqqq.supabase.co';

  group('resolveFleaberSupabaseEnv Mission 310.2 PROD-only', () {
    test('debug empty → PROD defaults when prodAnon provided', () {
      final r = resolveFleaberSupabaseEnv(
        fleaberEnv: '',
        envUrl: '',
        envAnon: '',
        isReleaseBuild: false,
        prodUrl: prodUrl,
        prodAnonKey: prodAnon,
      );
      expect(r.envLabel, 'production');
      expect(r.url, prodUrl);
      expect(r.anonKey, prodAnon);
    });

    test('production com URL+anon → prod', () {
      final r = resolveFleaberSupabaseEnv(
        fleaberEnv: 'production',
        envUrl: prodUrl,
        envAnon: prodAnon,
        isReleaseBuild: true,
      );
      expect(r.envLabel, 'production');
      expect(r.url, prodUrl);
      expect(r.anonKey, prodAnon);
    });

    test('production sem URL → erro', () {
      expect(
        () => resolveFleaberSupabaseEnv(
          fleaberEnv: 'production',
          envUrl: '',
          envAnon: prodAnon,
          isReleaseBuild: false,
          prodAnonKey: prodAnon,
        ),
        throwsA(isA<FleaberSupabaseEnvError>()),
      );
    });

    test('production com URL TEST → erro', () {
      expect(
        () => resolveFleaberSupabaseEnv(
          fleaberEnv: 'production',
          envUrl: testUrl,
          envAnon: prodAnon,
          isReleaseBuild: true,
        ),
        throwsA(isA<FleaberSupabaseEnvError>()),
      );
    });

    test('production com URL noutro projecto → erro', () {
      expect(
        () => resolveFleaberSupabaseEnv(
          fleaberEnv: 'production',
          envUrl: 'https://abcdefghijklmnop.supabase.co',
          envAnon: prodAnon,
          isReleaseBuild: true,
        ),
        throwsA(
          isA<FleaberSupabaseEnvError>().having(
            (e) => e.message,
            'message',
            contains(kFleaberProductionProjectRef),
          ),
        ),
      );
    });

    test('release sem production → erro', () {
      expect(
        () => resolveFleaberSupabaseEnv(
          fleaberEnv: '',
          envUrl: '',
          envAnon: '',
          isReleaseBuild: true,
          prodAnonKey: prodAnon,
        ),
        throwsA(isA<FleaberSupabaseEnvError>()),
      );
    });

    test('staging env refused', () {
      expect(
        () => resolveFleaberSupabaseEnv(
          fleaberEnv: 'staging',
          envUrl: '',
          envAnon: '',
          isReleaseBuild: false,
          prodAnonKey: prodAnon,
        ),
        throwsA(isA<FleaberSupabaseEnvError>()),
      );
    });

    test('allowStagingRelease refused', () {
      expect(
        () => resolveFleaberSupabaseEnv(
          fleaberEnv: 'production',
          envUrl: prodUrl,
          envAnon: prodAnon,
          isReleaseBuild: true,
          allowStagingRelease: true,
        ),
        throwsA(isA<FleaberSupabaseEnvError>()),
      );
    });
  });
}
