# INTEGRITY MANIFEST — Mission 321-C1-E01 (pré-publicação / bake tip `43b19f09`)

**Momento:** pós-bake Hub+APK · standby Owner  
**Data:** 2026-12-14 ~13:40 Europe/Lisbon  
**Autor:** C1

## Baseline

| Campo | Valor |
|---|---|
| Branch tip | `43b19f09ef605d5f81a152229723683023d6bffb` |
| open_c1 | **0** |
| owner_defer | **39** |
| owner_assist_retest | **2** |
| goal_complete | **false** |
| C3 handoff | **blocked** — Owner ack required (explicit: do not hand off) |

## Builds

| Artefacto | Valor |
|---|---|
| Hub fleaber_build | `3210-c1-e01-post-e373-20261214_133220` |
| Hub stamp | `321-C1-E01` |
| Hub git_sha live | `43b19f09…` LIVE_STAMP_OK |
| APK 3210 SHA256 | `EF8CCFD89B89371A3E0FC4DEF71021B1BFA2F1E827B1973678696FB32CDB9400` |
| APK TCL | JRK7AINR9DIJEQ8P versionCode=3210 · freed |
| APK Redmi | a698f0de versionCode=3210 · freed |

## Backend

| Item | Valor |
|---|---|
| stripe-webhook drift | **repo == PROD** (1674/1674; 21 markers) — no deploy |
| refund-order drift | **synced from PROD** → repo == PROD (631/631; was local stub behind) |
| Quarantine enforce | LM-01564 applied PROD earlier this tip |

## Flags

Stripe TEST · DPD comercial OFF · ship_by OFF · **NO-GO**

## Owner lists

See `OWNER_DEFER_LIST_321.md` (39 defer + 2 assist_retest).

## ZIP

`00-fleahub-zips/321-C1-E01.1-bake-standby-*`
