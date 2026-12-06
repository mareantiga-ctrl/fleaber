# INTEGRITY_MANIFEST — Missão 312

**Momento:** encerramento bake A3  
**Data (UTC):** 2026-12-06T15:55:07Z  
**Autor:** A3 (bake) · Commander C1

## Baseline

| Campo | Valor |
|---|---|
| Missão anterior | 311 (`311-C1` / APK 3110–3111 / tip `dd3823b`) |
| Baseline commit | `310e50ecb9487ec3368b04710c3c0e3392b86b23` (master tip pós-#45) |
| Baseline APK / Hub | APK **3120** · Hub **312-C1** `3120-c1-20261206_155450` |

## Git

| Campo | Valor |
|---|---|
| Branch bake | `cursor/a3-312-bake-final-0390` @ tip `310e50e` |
| Commit efectivo | `310e50ecb9487ec3368b04710c3c0e3392b86b23` |
| Confirma tip #41–#45? | **sim** — #45 SEGUIR merge tip |
| `git status` resumido | bake worktree clean tip + bake script commits |
| Untracked relevantes | `third_party/flutter_webrtc` junction local (not in git) |
| Ignored com risco | `assets/jsons/live_cover_catalog.json` restored from main for Hub gate |

## Builds

| Artefacto | Versão / stamp | SHA256 | Notas |
|---|---|---|---|
| APK | 3120 / 1.0.0 / **312-C1** | `2B7DBCB6AFC1B1112FD73A8A49FE07DB2C2FD5F496F9EE5AE35FBCA505D761E6` | PROD defines |
| APK instalado TCL | versionCode=**3120** | device=`a698f0de` | OK 15:49:52 |
| APK instalado Redmi | versionCode=**3120** | device=`JRK7AINR9DIJEQ8P` | OK 15:50:13 |
| Hub | stamp=**312-C1** · fleaber_build=`3120-c1-20261206_155450` | git_sha=`310e50e…` | https://fleaber.pt/fleahub/ |

## Backend

| Item | Valor |
|---|---|
| Migrações aplicadas nesta bake | nenhuma (bake only) |
| Edge publicadas | nenhuma nesta ronda |
| Drift guard | N/A bake |

## Flags

Stripe TEST · DPD comercial OFF · ship_by OFF · NO-GO · FIXED≠C3 PASS

## Matriz

Sem delta C3 / 927 nesta bake.

## Findings abertos

- Dual-bar GRAVADO player: spot **SKIP/NEEDS_EVIDENCE** (home GRAVADO → profile; no VOD player opened; 0 lives)
- OBS Encomendas: possible duplicate DPD transport lines on one card (not claimed FIXED)

## Backups recuperáveis

- OVH pre-publish backup: `/var/backups/fleaber-pt/pre_272_20261206_155506` (from publish log)
- Previous Hub release: `311-C1`
- Evidence: `00-fleahub-zips/312-work/a3-evidence/`

---

## Momento — pré-publicação A1 E81 (DE-312-16 / DE-312-20)

**Data (Europe/Lisbon):** 2026-12-06 ~16:20 UTC  
**Autor:** A1 · tip baseline master `67774b5` (#46)

| Campo | Valor |
|---|---|
| Branch | `cursor/a1-312-e81-reserve-dispute-a1b0` |
| Tip rebase | `67774b5` |
| Migrações novas (repo) | `20261206140000_a1_312_e81_reserve_lineage_lock_batata.sql` · `20261206141000_a1_312_e81_dispute_order_link_heal_batata.sql` |
| Edge (repo) | `supabase/functions/stripe-webhook/index.ts` (charge→PI + PI override) |
| Soft-hold 300 | **NÃO** reintroduzido |
| PROD apply / edge deploy | **PENDENTE** CredMan/pooler (MCP Free-org only nesta VM) |
| Stripe | TEST only · NO-GO · ≠ C3 PASS |
| HOLD | DE-312-05 · DE-312-07 |

---

## Momento — encerramento A1 E81 código (#49)

**Data (Europe/Lisbon):** 2026-12-06 ~16:27 UTC  
**Autor:** A1

| Campo | Valor |
|---|---|
| PR | [#49](https://github.com/mareantiga-ctrl/fleaber/pull/49) **MERGED** |
| Merge commit | `5592f632799258c3e8fa74b59527e10c8e3022c3` |
| Head commit | `cffcbc3a79ef7bf8666ed7961ca1a0e856babd9d` |
| CI | 2× `refuse-test-project` SUCCESS |
| PROD mig apply + stripe-webhook deploy | **handed to Windows ops** `bc-2ccb98b2` |
| Soft-hold 300 | not present |
| ≠ C3 PASS · Stripe TEST · NO-GO | yes |

---

## Momento — A3 E81 FINAL bake (3121 / 312-C1-E02)

**Data (Europe/Lisbon):** 2026-12-06 ~16:41–16:50  
**Autor:** A3 bake · tip `1e9953b` (#49+#50)

| Campo | Valor |
|---|---|
| Branch | `cursor/a3-312-e81-bake-final-54d0` |
| Commit tip baked | `1e9953b3b39181f0bb87f5c34e0da334feb26080` |
| APK | **3121** / stamp **312-C1-E02** · SHA256 `69AE71CF181D1AA984C58B9DD5FF5462178BEB688DDF9D2AD3598C5BB2846EED` |
| Hub | stamp **312-C1-E02** · fleaber_build `3121-c1-e02-20261206_164429` |
| Devices | TCL+Redmi versionCode **3121** |
| Lives | active=0 · live=0 |
| Stripe bridges | restored post-publish (Caddy left intact in script thereafter) |
| ≠ C3 PASS · Stripe TEST · NO-GO | yes |
