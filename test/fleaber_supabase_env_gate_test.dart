import 'package:fleaber/backend/supabase/supabase.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mission 310.1 negative tests 1–2 (+ release / prod-ref guards).
/// A4 expects: empty prod URL throws; prod+TEST URL throws; product build
/// without defines throws; explicit PROD accepted.
void main() {
  const prodUrl = 'https://bpmpkzwnrbmuqnhgdscf.supabase.co';
  const testUrl = 'https://fxdknzrqjenzqcvnwqqq.supabase.co';

  group('Mission 310.1 supabase env gate (negatives)', () {
    test('NEG1: production without URL refuses silent test fallback', () {
      expect(
        () => fleaberResolveSupabaseUrl(defineUrl: '', defineEnv: 'production'),
        throwsA(isA<StateError>()),
      );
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

    test('product/release build without FLEABER_ENV refuses silent TEST', () {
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

    test('local/dev without defines keeps test project default (non-product)', () {
      final url = fleaberResolveSupabaseUrl(defineUrl: '', defineEnv: '');
      expect(url.contains('fxdknzrqjenzqcvnwqqq'), isTrue);
    });
  });
}
