# Owner decision queue — Mission 321 (standby after bake)

**Tip:** `43b19f09` · **open_c1=0** · **goal_complete=false** · **Do NOT hand off to C3** until Owner ack.

Generated: 2026-12-14 ~13:40 Europe/Lisbon

## Bake status (this round)

| Artefact | Result |
|---|---|
| stripe-webhook | **repo == PROD** (1674 lines; all 21 markers) — no deploy |
| refund-order | **repo == PROD** (synced from PROD; was 618→631) — no deploy |
| Hub | Published `3210-c1-e01-post-e373-20261214_133220` · git_sha `43b19f09` · LIVE_STAMP_OK |
| APK 3210 | SHA256 `EF8CCFD89B89371A3E0FC4DEF71021B1BFA2F1E827B1973678696FB32CDB9400` · installed TCL `JRK7AINR9DIJEQ8P` + Redmi `a698f0de` · **phones freed** |

---

## OWNER_DEFER — 39 (Owner decision)

Grouped for reading. Full JSON: `provas/honest_remainder_sweep_321.json`.

### Stripe TEST / expire-resume (Owner cycle)

| ID | Reason |
|---|---|
| LM-00683 | Owner Stripe TEST cancel→expire→resume |
| LM-00684 | Owner Stripe TEST cancel→expire→resume |
| LM-00719 | Owner Stripe TEST cancel→expire→resume |

### DPD / carrier / NO-GO flags

| ID | Reason |
|---|---|
| LM-00706 | DPD OFF / NO-GO flags |
| LM-00748 | DPD OFF / NO-GO (label/carrier/ops) |
| LM-01056 | DPD OFF / NO-GO (label/carrier/ops) |
| LM-01090 | DPD OFF / NO-GO (label/carrier/ops) |
| LM-01112 | DPD OFF / NO-GO (label/carrier/ops) |
| LM-01119 | DPD OFF / NO-GO (label/carrier/ops) |
| LM-01205 | DPD OFF / NO-GO (label/carrier/ops) |
| LM-01240 | DPD OFF / NO-GO (label/carrier/ops) |
| LM-01332 | DPD OFF / NO-GO (label/carrier/ops) |
| LM-01397 | DPD OFF / NO-GO (label/carrier/ops) |
| LM-01398 | DPD OFF / NO-GO (label/carrier/ops) |
| LM-01404 | DPD OFF / NO-GO (label/carrier/ops) |
| LM-01538 | DPD OFF / NO-GO (label/carrier/ops) |

### Historical finance orphans (no C1 money mutate)

| ID | Reason |
|---|---|
| LM-01221 | Same as LM-01324 orphan population |
| LM-01324 | Owner-assist finance heal historical orphan pago |
| LM-01351 | historical pago without money signals |
| LM-01361 | pago without PaymentIntent (historical) |
| LM-01369 | residual pago without payment proof |
| LM-01537 | pago with cents but no Stripe CS/PI |
| LM-01541 | legacy pago/enviado/entregue null Stripe |
| LM-01563 | paid without stripe events/modality (historical) |

### Platform / ops / network / disk

| ID | Reason |
|---|---|
| LM-01162 | Staging↔PROD drift intentional until TEST retired |
| LM-01225 | schema_migrations tracking not exposed on pooler |
| LM-01228 | local 20261112 mig drift vs PROD |
| LM-01349 | incomplete credential rotation after secret-probe removal |
| LM-01360 | seller deadline / weight / delta automation flags OFF |
| LM-01371 | hourly Edge HTTP 5s timeouts (cron/platform budget) |
| LM-01381 | long-lived publishable anon JWT (platform) |
| LM-01386 | many QA APKs retained under trees (disk hygiene) |
| LM-01396 | DB direct host IPv6-only from this network |
| LM-01517 | pg_net `net.*` PUBLIC ACL owned by supabase_admin (postgres cannot revoke) |
| LM-01532 | GoTrue `/auth/v1/settings` public with anon key (SDK needs) |
| LM-01544 | auth settings metadata (paired 01532) |
| LM-01561 | workstation local plaintext secrets (not repo PROD) |

### iOS / AASA

| ID | Reason |
|---|---|
| LM-01529 | AASA — Owner TEAMID / Apple association |
| LM-01565 | AASA TEAMID — Owner iOS Team ID / pre-launch |

---

## owner_assist_retest — 2 (Owner/C3 PASS FIRME revalidation)

| ID | Note |
|---|---|
| LM-00656 | owner_assist_retest — PASS FIRME retest (code historical / claimed elsewhere) |
| LM-00894 | owner_assist_retest — PASS FIRME retest (code historical / claimed elsewhere) |

---

## Explicit non-actions

- **No C3 handoff**
- **goal_complete=false** until Owner ack
- **PASS FIRME** only Owner/C3
- stripe-webhook + refund-order: **repo == PROD** (synced; no further deploy this standby)

## Post-bake Hub UX (tip 43b19f09 LIVE)

Evidence: `provas/ux_hub_postbake_321/` (home / marketplace+Filtros / filtros sheet / legal SPA privacy·terms·cookies·deletion). **≠ PASS FIRME.**
