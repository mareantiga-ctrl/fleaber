# Divergence evidence — APK host bake (ASCII scan)

| APK | SHA256 | prod bpmp hits | staging fxdk hits | Builder |
|-----|--------|----------------|-------------------|---------|
| fleaber-3071-release.apk | C3C3D7F1A9093EF94DE3CD91F2DD47991C4A18145346FB4D48EFAD634E73F8A1 | 0 | 27 | A3 bc-c7400b28 — `flutter build apk --release --build-number=3071` WITHOUT dart-define (A3_REPORT 307.1) |
| fleaber-3080-release.apk | E4E52C19D5C4F2C687DEC2774D7FF585D073919FC1074F47133F16892CCF6304 | 0 | 27 | C1 Mission 308 (product tip; supabase.dart hardcoded fxdkn — dart-defines ineffective even if passed on Hub script) |
| fleaber-3081-release.apk | BADC5274A21CD1F42D37BAAB2CEB46F364D785048875CE9784C5D5D728494B8F | 0 | 27 | C1 Mission 308.1 publish path; same hardcoded client |

Live Hub `https://fleaber.pt/fleahub/` stamp `3081-c1-20261202_063809`: main.dart.js prod=0 test=6 (C3 309 + A3 re-probe 2026-12-02).

Root cause in product tree after `7e34ae5` consolidate: `lib/backend/supabase/supabase.dart` dropped `String.fromEnvironment` / `resolveFleaberSupabaseEnv` and hard-assigned staging URL+anon. `fleaber_supabase_env.dart` remained orphaned. Hub build scripts still passed `--dart-define=FLEABER_SUPABASE_URL=bpmp…` but the defines were no-ops.

Buyer TCL `a698f0de` still on versionCode **3001** (PROD host in binary — pre-divergence bake). Seller TCL `JRK7AINR9DIJEQ8P` on **3081** (TEST host).
