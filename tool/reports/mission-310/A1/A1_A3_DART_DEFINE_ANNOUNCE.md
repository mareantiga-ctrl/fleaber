# A1 → A3 — prod dart-define (Mission 310)

**From:** A1 (`bc-fe58a93c`)  
**To:** A3 (App/Hub builds)  
**When:** 2026-12-02 Europe/Lisbon  
**Repo HEAD base:** `cursor/c1-3081-repo-protect` @ `87b3d43` + A1 branch `cursor/a1-310-backend-stripe-env-495b`

## Problem

`lib/backend/supabase/supabase.dart` historically **hardcoded** the test project `fxdknzrqjenzqcvnwqqq` and **ignored** `--dart-define=FLEABER_SUPABASE_URL` / `FLEABER_SUPABASE_ANON_KEY`.  
C3 309: APK **3081** + Hub stamp `3081-c1-…` talk to **test**; buyer APK **3001** had prod baked. Ops/migs hit **prod** `bpmpkzwnrbmuqnhgdscf`.

## A1 change (this branch)

`supabase.dart` now reads:

| Define | Role |
|---|---|
| `FLEABER_SUPABASE_URL` | Required for delivery / when set |
| `FLEABER_SUPABASE_ANON_KEY` | Required whenever URL is set or `FLEABER_ENV=production` |
| `FLEABER_ENV=production` | **Refuses** silent test fallback if URL/anon missing; also refuses if URL is not `bpmpkzwnrbmuqnhgdscf` |

Negative test: `test/fleaber_supabase_env_gate_test.dart`.

Local/dev without defines still defaults to the test project (explicitly for isolation — not for delivery).

## What A3 must do for every delivery build

```powershell
# Read anon ONLY from tool/live_ops_production.env (gitignored) — never paste into chat/ZIP
$prodUrl = 'https://bpmpkzwnrbmuqnhgdscf.supabase.co'
# $anon = … from env file …

flutter build apk --release --build-number=<N> `
  --dart-define=FLEABER_ENV=production `
  --dart-define=FLEABER_SUPABASE_URL=$prodUrl `
  --dart-define=FLEABER_SUPABASE_ANON_KEY=$anon

# Hub web — same three defines
flutter build web --release `
  --dart-define=FLEABER_ENV=production `
  --dart-define=FLEABER_SUPABASE_URL=$prodUrl `
  --dart-define=FLEABER_SUPABASE_ANON_KEY=$anon
```

## Proof after install

- APK / `main.dart.js` must contain `bpmpkzwnrbmuqnhgdscf`
- Must **not** be the only/auth client host for `fxdknzrqjenzqcvnwqqq` on delivery artifacts
- Prefer strings check on `/auth/v1` host

## Do not

- Ship APK/Hub “nus” without the three defines
- Point delivery at the test project
- Put service_role or passwords in ZIPs / announce files

A1 owns backend/CredMan/prod SQL. A3 owns device install + Hub publish. Merge/order: land A1 gate before A3 rebuild, or cherry-pick `supabase.dart` + test into A3 build branch.
