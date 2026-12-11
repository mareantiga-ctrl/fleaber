# INTEGRITY_MANIFEST — Missão 317 (merge + PROD + bake)

**Momento:** merge PRs #68–#71 → PROD ops → bake APK3170 / Hub 317-C1-E01  
**Data (Europe/Lisbon):** 2026-12-10  
**Autor:** C1 Windows merge/validate worker

## Baseline

| Campo | Valor |
|---|---|
| Missão anterior | 316-C1-E02 tip / E94 pack |
| Baseline commit | `7f9d43a` (`origin/master`) |
| Baseline APK / Hub | APK **3160** · Hub **316-C1-E01** (E94 gate) |

## Git

| Campo | Valor |
|---|---|
| Branch | `cursor/mission-317-merge-validate-33ac` |
| PRs merged | #68 Stripe G9 · #71 Stock/conjunto · #69 Reviews/cancel/chat · #70 Hub+UI |
| Confirma tip `7f9d43a`? | sim — merge base |
| Untracked relevantes | bake/evidence under `tool/reports/mission-317/` + ZIP |

## Builds

| Artefacto | Versão / stamp | Notas |
|---|---|---|
| APK | **3170** | PROD-only dart-defines · install `a698f0de` |
| Hub | **317-C1-E01** | OVH publish · preserve Caddy/Stripe bridges |
| Edge | `create-payment-intent` + `create-live-tip-checkout` | PROD deploy after merge |
| Apex | `deploy/fleaber_pt/stripe-{success,cancel}/` | no Hub soft-fallback |

## Backend

| Item | Valor |
|---|---|
| Migrações | `20261210120000_c1_317_ghost_stock_bundle_quote_gate_batata.sql` · `20261210130000_c1_317_seller_review_rls_cancel_bump_batata.sql` (PROD CredMan) |
| Drift guard | do not publish stubs; no stripe-webhook/refund/connect changes |

## Flags

Stripe TEST · DPD comercial OFF · ship_by OFF · **NO-GO** · **FIXED ≠ C3 PASS** · never Supabase TEST · ONE phone `a698f0de`

## Matriz

13 Owner defects / 18 RED — per-defect BD / RT / UX on product (see `mission-317-validation-matrix.md` in store). Do **not** reopen G10 LM-01599 (PASS FIRME E94). G12 KEEP_AUTH_WALL.

## Findings abertos

Product validation + C3 retest required — FIXED_CODE alone is not PASS.

## Hotfix — Hub GRAVADO black+spinner after #72 (2026-12-10 Europe/Lisbon)

| Campo | Valor |
|---|---|
| Momento | **Início hotfix** (playback restore) |
| Baseline tip | `c50d3bf` (merge #72 mux-player cover) |
| Regression | Owner GRAVADO Hub: black stage + teal spinner · no image/sound · shot `owner-hub-player-black-spinner-20261210.png` |
| Branch | `cursor/mission-317-hub-player-playback-481c` |
| Fix | Restore pre-#72 `player.mux.com` iframe; remove `@mux/mux-player` CDN; keep exact 9:16 stage + light Scaffold |
| Cover | Deferred — iframe cannot safely object-fit cover; FIXED_CODE playback ≠ content≈stage |
| Hub republish | **Windows after merge** (not done in this cloud turn) |
| Flags | NO-GO · FIXED ≠ C3 PASS · Stripe TEST · DPD OFF |

## Cover-fill — first-party `<video>` after Owner tiny correction (2026-12-10 Europe/Lisbon)

| Campo | Valor |
|---|---|
| Momento | **E06 published — Owner FAIL** |
| Baseline tip | `ed4b8de` (merge #73 iframe restore / Hub 317-C1-E05) |
| Owner E06 shot | `owner-hub-e06-beige-empty-tiny.png` — beige empty tiny, no frame |
| Branch | `cursor/mission-317-hub-cover-hls-32c2` |
| E06 attempt | First-party `<video>` + MP4/hls — **FAIL in PROD** |
| Root cause | Owner VOD `Imbtc9tc…`: Mux `/high.mp4` **404**; `.m3u8` 200; player.mux.com 200. Empty `<video>` surface; fallback incomplete |
| E07 fix | Restore proven `player.mux.com` iframe + CSS `scale` cover crop; **no** mux-player; **no** MP4-first video |
| Hub republish | stamp `317-C1-E07` |
| Flags | NO-GO · FIXED ≠ C3 PASS · Stripe TEST · DPD OFF |

## Backups recuperáveis

Git branch + PR merges · CredMan PROD · store `internal/mission-317-*` · ZIP `00-fleahub-zips/317-C1-E05.zip` (archive on E06)
