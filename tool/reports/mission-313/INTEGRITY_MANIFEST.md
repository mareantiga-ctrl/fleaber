# INTEGRITY_MANIFEST — Missão 313

**Momento:** encerramento bake A3  
**Data (Europe/Lisbon):** 2026-12-07  
**Autor:** A3 bake (Windows DESKTOP-7V43EAE)

## Baseline

| Campo | Valor |
|---|---|
| Missão anterior | 312-C1-E02 (`3121-c1-e02-20261206_164429` @ `1e9953b`) |
| Merge tip autorizado | `6a6c8f579ca75e91d67c6800313b76e580eb32c8` (#53 + #52) |
| Bake tip efectivo | `fffc3893a5bf2a03d88f008de252b75585bbc601` (#54 bake-blocker + publish scripts) |

## Git

| Campo | Valor |
|---|---|
| Branch | `cursor/a3-313-bake-final-8fa9` |
| Commit efectivo | `fffc389` |
| Confirma `6a6c8f5`? | **sim** — ancestor of bake tip; ER-001 `ignoreDuplicates` present |
| `git status` resumido | bake branch clean of product deltas except local untracked rules/zips |
| Untracked relevantes | `00-fleahub-zips/313-work/**` evidence (not secrets) |
| Bake-blocker | `lib/utils/pt_postal.dart` `_withTimeout` → `Future<T>` (release null-safety) |

## Builds

| Artefacto | Versão / stamp | SHA256 | Notas |
|---|---|---|---|
| APK | `1.0.0+3130` | `38C29A1249BA6D37C1ED67F64AD9F12A4E2B57E3D4F50D4880835237EB276930` | PROD dart-defines; TEST URL hits=0 |
| APK TCL | versionCode=3130 | device=`a698f0de` | installed 2026-12-07 09:17:42 Europe/Lisbon; USB offline at free-pass |
| APK Redmi | versionCode=3130 | device=`JRK7AINR9DIJEQ8P` | rematch install + force-stop |
| Hub | `313-C1-E01` / `3130-c1-e01-20261207_092535` | git_sha=`fffc389…` | live https://fleaber.pt/fleahub/ |

## Backend

| Item | Valor |
|---|---|
| Migrações nesta bake | nenhuma |
| Edge `pt-postal-resolve` | already PROD redeployed (A4) — re-probe **PROBE_PASS** (Lisboa / Castanheira do Ribatejo) |
| Caddy | **PRESERVED** (no `/etc/caddy` overwrite); DE-312-13 Stripe file_server handles still present |
| Stripe bridges | apex+Hub success/cancel HTTP **200** |
| Lives | remaining_count=**0** (PROD CredMan RO/write end scan) |

## Flags

Stripe TEST · DPD comercial OFF · ship_by OFF · NO-GO · photo OWNER_GATED HOLD · ≠ C3 PASS

## Findings abertos

- Device UI deep spots (Definições load / CP autofill / Bloquear gesture) = structural + Hub JS markers; full C3 retest pending Master GO.
- TCL USB offline after first successful 3130 install (same APK SHA as rematch).

## Backups recuperáveis

- OVH pre-publish: `/var/backups/fleaber-pt/pre_272_20261207_092819`
- Previous release: `/var/www/fleaber-pt/releases/312-C1-E02`
