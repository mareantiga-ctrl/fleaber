# INTEGRITY_MANIFEST — Missão 314

**Momento:** encerramento A3 bake  
**Data (Europe/Lisbon):** 2026-12-07 ~19:21  
**Autor:** A3 (Windows DESKTOP-7V43EAE)

## Baseline

| Campo | Valor |
|---|---|
| Missão anterior | 313 (tip merge #54 `2a0699d`) |
| Baseline pré-314 | `9e2c507` (#55) then hotfix `#56` |
| Bake tip efectivo | **`caa57234e62182e07ce975dfd008a504afd3ab63`** |

## Git

| Campo | Valor |
|---|---|
| Branch bake | `cursor/a3-314-bake-final-745e` |
| Commit efectivo (produto) | `caa57234e62182e07ce975dfd008a504afd3ab63` |
| Confirma tip master? | sim (`caa5723` = origin/master at bake) |
| Inclui #55? | sim (ancestor) |
| Inclui #56? | sim (tip merge) |
| Untracked relevantes | evidência local + scripts bake |

## Builds

| Artefacto | Versão / stamp | SHA256 | Notas |
|---|---|---|---|
| APK | `1.0.0+3140` | `606043D1E0CF382CD48B7DFCDCDCC4D0D2EEE4E29D36BE005244C1B20EBBD7B0` | PROD-only gate OK |
| Hub | `314-C1-E01` / `3140-c1-e01-20261207_191839` | git_sha=`caa5723…` | live https://fleaber.pt/fleahub/ |
| Hold ZIP | archived | `16F6242B…` | `_archive_314/` — not product |

## Backend

| Item | Valor |
|---|---|
| Migrações nesta bake | nenhuma |
| Edge publicadas | nenhuma nesta bake |
| PROD project | `bpmpkzwnrbmuqnhgdscf` only |
| Stripe | TEST · bridges 200 · Caddy preserved |
| DPD / ship_by | OFF |
| Lives activas pós-bake | **0** |

## Flags

Stripe TEST · DPD comercial OFF · ship_by OFF · NO-GO · FIXED≠C3 PASS · photo OWNER_GATED HOLD

## Findings abertos

- Device gesture C3 retest App login → Home (AC-0003) — **C3 / Master**
- Photo ER-004 — OWNER_GATED

## Backups

OVH pre-publish backup via `ovh_backup_and_publish_272.sh` (stamp `314-C1-E01`; log `tool/reports/mission-314/provas/publish_314.log`)
