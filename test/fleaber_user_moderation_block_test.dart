import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Static guard for ER-001 / OWN-313-BLOCK-USER-PG.
///
/// Runtime PostgREST proof needs PROD JWT (CredMan / device). This test locks
/// the structural client contract so merge-duplicates cannot regress silently.
void main() {
  test('user_blocks block path uses ignoreDuplicates onConflict', () {
    final src = File('lib/utils/fleaber_user_moderation.dart').readAsStringSync();
    expect(src.contains("from('user_blocks')"), isTrue);
    expect(src.contains('ignoreDuplicates: true'), isTrue);
    expect(src.contains("onConflict: 'blocker_id,blocked_id'"), isTrue);
    // Must not regress to bare upsert (merge-duplicates → needs UPDATE).
    final upsertBare = RegExp(
      r"from\('user_blocks'\)\.upsert\(\s*\{[^}]*\}\s*\)",
      multiLine: true,
    );
    expect(upsertBare.hasMatch(src), isFalse);
  });
}
