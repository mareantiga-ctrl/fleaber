# Checkpoint — 321-C1-E01 (C1) standby Owner

**Europe/Lisbon:** 2026-12-14 ~14:05  
**Code bake tip:** `43b19f09` · **docs tip:** (this commit)  
**Hub LIVE:** `3210-c1-e01-post-e373-20261214_133220` · git_sha `43b19f09` · LIVE_STAMP_OK  
**APK 3210:** SHA256 `EF8CCFD89B89371A3E0FC4DEF71021B1BFA2F1E827B1973678696FB32CDB9400` · TCL+Redmi · **freed** (Redmi soft-reboot to clear sticky NotificationShade)  
**NO-GO** · Stripe TEST · DPD OFF · PROD · **goal_complete=false** · **Do NOT hand off to C3**

## Counts

| Bucket | N |
|---|---:|
| open_c1 | **0** |
| owner_defer | **39** |
| owner_assist_retest | **2** |
| FIXED_CODE claimed (LM ids) | **116** |

Owner queue: `OWNER_DEFER_LIST_321.md`

## Edges drift (post sync)

| Function | Status |
|---|---|
| stripe-webhook | repo == PROD |
| refund-order | repo == PROD (synced from PROD earlier this mission) |

## Post-bake Hub UX (this wake)

`provas/ux_hub_postbake_321/` against LIVE tip `43b19f09`:

- Hub home Diretos + GRAVADO
- Marketplace + Filtros button + hearts
- Filtrar Marketplace sheet
- Legal SPA: privacy / terms / cookies / data-deletion (no Conta shell)

**≠ PASS FIRME** · FIXED_CODE evidence only

## Pending Owner

- Decide OWNER_DEFER **39** + assist_retest **2** (`OWNER_DEFER_LIST_321.md`)
- Ack before any C3 / PASS FIRME
- goal_complete stays **false** until Owner ack

## ZIP this round

See `00-fleahub-zips/321-C1-E01.1-postbake-ux-standby-*` + refreshed `321-C1-E01.zip`
