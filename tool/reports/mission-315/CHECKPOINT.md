# CHECKPOINT — Mission 315 C1 E01 bake

**Ts:** 2026-12-08 Europe/Lisbon  
**Status:** BAKE_DONE · FIXED ≠ C3 PASS · **NO-GO** comercial  
**Tip:** `54c5a34` (#58+#59+#60+#61)

## Delivered

| Item | Value |
|---|---|
| APK | `1.0.0+3150` · SHA-256 `DFA32465BBC5AEC30F6E778E181A41B9ACCBCB07B2C00124424B4534299BBC6F` |
| Phone | **JRK7AINR9DIJEQ8P** only · versionCode=3150 · force-stopped (free) |
| Hub stamp | **315-C1-E01** · fleaber_build `3150-c1-e01-20261208_090525` |
| Hub URL | https://fleaber.pt/fleahub/ |
| Supabase | PROD `bpmpkzwnrbmuqnhgdscf` only |
| Flags | Stripe TEST · DPD OFF · ship_by OFF · NO-GO |

## PRs

| PR | Slice |
|---|---|
| #58 | Porto CP / Edge |
| #59 | App live/recording/vacation/bag/Seguir/Home GRAVADO |
| #60 | Hub video/bag/tips/catalog/Diretos/Hub3141 |
| #61 | Compile null-coalesce `server.source` (bake unblock) |

## Smoke (C1 technical only)

- APK strings gate PROD OK / TEST URL 0
- Hub base-href + catalog + structural markers + Stripe bridges 200
- Unit `live_row_playback_status_test.dart` 4/4 PASS
- Static presence of repair surfaces (player, vacation, home grid, hub layout, tip, pt_postal)
- **Not** C3 functional retest

## C3 next

All Owner E87 IDs → **CORRIGIDO — FALTA RETESTAR** (see `ID_MAP_FIXED_DEFECTS.csv`).

## Pendências

- C3 full retest ownership
- Commercial GO blocked
