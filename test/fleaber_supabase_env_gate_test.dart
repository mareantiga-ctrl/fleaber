import 'package:fleaber/backend/supabase/supabase.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mission 310.2 negatives — fail-closed PROD only (including debug default).
void main() {
  const prodUrl = 'https://bpmpkzwnrbmuqnhgdscf.supabase.co';
  const testUrl = 'https://fxdknzrqjenzqcvnwqqq.supabase.co';

  group('Mission 310.2 supabase env gate', () {
    test('NEG1: production without URL uses PROD default (never TEST)', () {
      final url =
          fleaberResolveSupabaseUrl(defineUrl: '', defineEnv: 'production');
      expect(url.contains('bpmpkzwnrbmuqnhgdscf'), isTrue);
      expect(url.contains('fxdknzrqjenzqcvnwqqq'), isFalse);
    });

    test('NEG2: production define with TEST URL throws', () {
      expect(
        () => fleaberResolveSupabaseUrl(
          defineUrl: testUrl,
          defineEnv: 'production',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('fxdknzrqjenzqcvnwqqq'),
          ),
        ),
      );
    });

    test('NEG2b: production URL must contain PROD ref', () {
      expect(
        () => fleaberResolveSupabaseUrl(
          defineUrl: 'https://example.supabase.co',
          defineEnv: 'production',
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('explicit prod URL is accepted', () {
      expect(
        fleaberResolveSupabaseUrl(defineUrl: prodUrl, defineEnv: 'production'),
        prodUrl,
      );
    });

    test('URL without anon refuses test anon', () {
      expect(
        () => fleaberResolveSupabaseAnonKey(
          defineAnon: '',
          defineUrl: prodUrl,
          defineEnv: '',
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('product/release build without FLEABER_ENV refuses', () {
      expect(
        () => fleaberResolveSupabaseUrl(
          defineUrl: '',
          defineEnv: '',
          isProductBuild: true,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('product build + production + empty anon refuses', () {
      expect(
        () => fleaberResolveSupabaseAnonKey(
          defineAnon: '',
          defineUrl: prodUrl,
          defineEnv: 'production',
          isProductBuild: true,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('OM-A1-3102: debug without defines defaults to PROD (never TEST)', () {
      final url = fleaberResolveSupabaseUrl(defineUrl: '', defineEnv: '');
      expect(url.contains('bpmpkzwnrbmuqnhgdscf'), isTrue);
      expect(url.contains('fxdknzrqjenzqcvnwqqq'), isFalse);
    });

    test('OM-A1-3102: explicit TEST URL refused even in debug', () {
      expect(
        () => fleaberResolveSupabaseUrl(defineUrl: testUrl, defineEnv: ''),
        throwsA(isA<StateError>()),
      );
    });

    test('OM-A1-3102: FLEABER_ENV=staging refused', () {
      expect(
        () => fleaberResolveSupabaseUrl(defineUrl: prodUrl, defineEnv: 'staging'),
        throwsA(isA<StateError>()),
      );
    });
  });
}
