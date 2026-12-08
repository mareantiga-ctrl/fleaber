# INTEGRITY_MANIFEST — Missão 315

**Momento:** encerramento  
**Data (Europe/Lisbon):** 2026-12-08  
**Autor:** A3 bake C1

## Baseline

| Campo | Valor |
|---|---|
| Missão anterior | 314-C1-E01 |
| Baseline commit | `15f2bba` (#58–#60) then bake tip `#61` `54c5a34` |
| Baseline APK / Hub | 3140 / 314-C1-E01 → **3150** / **315-C1-E01** |

## Git

| Campo | Valor |
|---|---|
| Branch bake | `cursor/a3-315-bake-final-107d` @ origin/master |
| Commit efectivo | `54c5a346a9b636d1a0c97619d4df15c6df3c8919` |
| Confirma tip #58–#61? | sim |
| `git status` resumido | tip clean for product; mission-315 reports untracked local |
| Untracked relevantes | `tool/reports/mission-315/*` bake artefacts (packaged in ZIP) |
| PRs | #58 Porto · #59 App · #60 Hub · #61 compile coalesce |

## Builds

| Artefacto | Versão / stamp | SHA256 | Notas |
|---|---|---|---|
| Código tip | `54c5a34` | — | bakeable |
| APK | `1.0.0+3150` | `DFA32465BBC5AEC30F6E778E181A41B9ACCBCB07B2C00124424B4534299BBC6F` | PROD-only gate OK |
| APK instalado | versionCode=3150 | device=JRK7AINR9DIJEQ8P | force-stopped |
| Hub | `315-C1-E01` / `3150-c1-e01-20261208_090525` | git_sha=`54c5a34…` | live https://fleaber.pt/fleahub/ |

## Backend

| Item | Valor |
|---|---|
| Migrações nesta bake | none |
| Edge | inherit #58 Porto (no rebake) |
| Drift guard | N/A bake slice |

## Flags

Stripe TEST · DPD comercial OFF · ship_by OFF · **NO-GO** · FIXED ≠ C3 PASS

## Matriz

E87 Owner nine → CORRIGIDO — FALTA RETESTAR (C3)

## Findings abertos

C3 retest · commercial GO blocked

## Backups recuperáveis

OVH `/var/backups/fleaber-pt/pre_272_20261208_090733` (publish log)
