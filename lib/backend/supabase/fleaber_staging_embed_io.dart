/// Mobile/desktop — staging anon **only** via dart-define (D20-F002).
/// Never hardcode JWT here: production release APK must not embed staging anon.
/// Debug/profile scripts pass `--dart-define=FLEABER_STAGING_ANON_KEY=…`.
library;

const String kFleaberStagingEmbedAnonKey = String.fromEnvironment(
  'FLEABER_STAGING_ANON_KEY',
  defaultValue: '',
);
