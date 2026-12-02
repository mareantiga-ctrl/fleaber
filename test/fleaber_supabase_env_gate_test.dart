import 'package:fleaber/backend/supabase/supabase.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Mission 310 supabase env gate', () {
    test('production without URL refuses silent test fallback', () {
      expect(
        () => fleaberResolveSupabaseUrl(defineUrl: '', defineEnv: 'production'),
        throwsA(isA<StateError>()),
      );
    });

    test('explicit prod URL is accepted', () {
      const url = 'https://bpmpkzwnrbmuqnhgdscf.supabase.co';
      expect(
        fleaberResolveSupabaseUrl(defineUrl: url, defineEnv: 'production'),
        url,
      );
    });

    test('URL without anon refuses test anon', () {
      expect(
        () => fleaberResolveSupabaseAnonKey(
          defineAnon: '',
          defineUrl: 'https://bpmpkzwnrbmuqnhgdscf.supabase.co',
          defineEnv: '',
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('local/dev without defines keeps test project default', () {
      final url = fleaberResolveSupabaseUrl(defineUrl: '', defineEnv: '');
      expect(url.contains('fxdknzrqjenzqcvnwqqq'), isTrue);
    });
  });
}
