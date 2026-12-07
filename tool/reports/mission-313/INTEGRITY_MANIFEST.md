# INTEGRITY_MANIFEST — Missão 313

**Momento:** início (A2 baseline)  
**Data (UTC):** 2026-12-07T08:54:39Z  
**Autor:** A2 (cloud)

## Baseline

| Campo | Valor |
|---|---|
| Missão anterior | 312 E02 / E81 (`39649a5` master tip pós-#51) |
| Baseline commit | `39649a5d246788f9f38b99df046e27b657cce4d9` |
| Baseline APK / Hub | APK **3121** / Hub **312-C1-E02** (entrega 312; bake 313 ainda não) |

## Git

| Campo | Valor |
|---|---|
| Branch | `cursor/a2-313-hub-settings-postal-dcdd` |
| Commit efectivo | `6cd11e9` (`fix(313): Hub account settings load + PT postal autofill`) |
| Confirma tip #51? | **sim** — branched from `origin/master` @ `39649a5` |
| `git status` resumido | A2 Hub settings + postal structural fixes |
| Untracked relevantes | nenhum material além de `test/pt_postal_test.dart` (adicionado) |
| Ignored com risco | n/a |

## Builds

| Artefacto | Versão / stamp | SHA256 | Notas |
|---|---|---|---|
| Código fonte (paths chave) | `lib/utils/pt_postal.dart`, `lib/pages/conta/*`, `lib/hub/seller/*`, `supabase/functions/pt-postal-resolve` | pending commit SHA | |
| APK | — | — | A3 bake later |
| Hub | — | — | A3 publish later |

## Backend

| Item | Valor |
|---|---|
| Migrações aplicadas nesta missão | nenhuma (A2 code-only so far) |
| Edge publicadas | `pt-postal-resolve` **repo updated; PROD redeploy PENDING** (Windows/CredMan) — client geoapi fallback covers until then |
| Drift guard | n/a (not stripe-webhook / refund / connect) |

## Flags

Stripe TEST · DPD comercial OFF · ship_by OFF · NO-GO

## Matriz

Delta vs 312: Owner defects Hub settings infinite load + CP autofill incomplete. A4 E82 dispatch ainda pendente à hora deste baseline.

## Findings abertos

- PROD Edge `pt-postal-resolve` ainda devolve locality comma-join para CPs com `Localidade` lista até redeploy.
- Photo-on-publish = OWNER_GATED (não imposto).
- A4 dispatch / `docs/c1-313-e82-cruzamento.md` ainda não no store.

## Backups recuperáveis

- Git branch `cursor/a2-313-hub-settings-postal-dcdd`
- Prior 312 manifests: `tool/reports/mission-312/INTEGRITY_MANIFEST.md`
