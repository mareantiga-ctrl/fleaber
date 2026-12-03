# A4 Phase 1 — Distribution 310.2 (pendências → A1 / A2 / A3)

**Date:** 2026-12-02 Europe/Lisbon · **Role:** A4 control  
**Flags:** **NO-GO** · no C3 mobilize · **no #60** · matrix **not** rewritten · C1 ≠ C3 PASS  
**Placar disk (unchanged):** 927 total · 814 approved · **51 FAIL** · **45 PARTIAL** · **16 BLOCKED** · **4 PASS_PROVISORIO** · **1 ADIADO owner**  
**Sources:** pack `310.1-C1-ENCERRAMENTO-BLOQUEIO-TEST-FLEABER.zip` · `HANDOFF_C3.md` · `LISTA_TRABALHO_3011.csv` · `MATRIZ_MESTRA_FLEABER.csv` · recon 300.1 (reference only)

---

## Rule that forbids false close

| Claim class | A4 treatment in 310.2 |
|---|---|
| Matrix `FAIL_ATUAL` / `PARTIAL` / `BLOCKED` | **Still open** for mission close — even if old C1 text said «corrigido tecnicamente» |
| «Schedulable / retestable after PROD» (310.1) | **≠ resolved** — only unblocks *when* to retest |
| Worklist `FAIL_CONFIRMADO` / `FAIL_CONFIRMADO_303` | **Still reproducible until proven otherwise** → fix owner A1/A2/A3 |
| PASS_PROVISORIO | Revalidate later — **not** a code ticket unless smoke fails |
| Owner ADIADO / DPD OFF / #60 / Master hold | **HOLD** — do not invent GO path |

Control ledger (columns required by brief): [`A4_CONTROLO_PENDENCIAS.md`](./A4_CONTROLO_PENDENCIAS.md).

---

## Bucket inventory (Phase 1 analysis)

| Bucket | N | Real status entering 310.2 | Fix vs hold |
|---|---:|---|---|
| FAIL_ATUAL (matrix) | 51 | Official open. Old recon: 37 «corrigido tecnicamente» / 6 «nesta missão» / 4 operational / 2 intentional / 2 audit misread — **none auto-closed** | FIX_NOW subset below + VERIFY after fix |
| PARTIAL | 45 | Official open; many need clean sample / Hub / money cycle | FIX_NOW where code; else sample/HOLD |
| BLOCKED | 16 | 7 DPD commercial OFF · tips/rifa/#60 · studio/live gates | Mostly **HOLD** |
| PASS_PROVISORIO | 4 | `SMS-KS` · `RT-D01-0102-HAP-0005` · `RT-D01-0303-HAP-0023` · `RT-D14-0402-HAP-0454` | Revalidate only |
| ADIADO owner | 1 | `RT-A4-2954-001-FLEABER-COM-SSL` | **Owner only** |
| 20 suspended screen retests | 20 | Env freeze lifted after 310.1 dual 3101+Hub — **states not cleared** | FIX if FAIL_CONFIRMADO; else VERIFY; **skip #60** |
| Known errors **fora da matriz** | ≥12 | Worklist / ops (stock 003/004, Hub anon product, orphan pay, apex 404, CPI qty, hand chat preview, CP autofill, …) | **FIX_NOW** |

---

## FORWARD NOW — A1 (TEST isolation)

Forward via C1. Do **not** wait for Phase 2.

| ID | What is still wrong | Action |
|---|---|---|
| `OM-A1-3102-SOURCE-TEST` | Tip still hardcodes `fxdkn…` in `lib/backend/supabase/supabase.dart` (A4 probe on worker tree) | Fail-closed PROD; **no silent TEST** even in debug/default path per brief |
| `OM-A1-3102-ALLOW-STAGING-OPS` | `FLEABER_ALLOW_STAGING_OPS` / staging loader still documentable bypass | **Remove** flag path |
| `OM-A1-3102-ALLOW-DESTRUCTIVE` | `deploy_edge_functions_safe.ps1` still has `-AllowDestructiveStaging` | **Remove** per brief; refuse TEST deploy unconditionally for delivery |
| `OM-A1-3102-BACKUP-FULL` | 310.1 had schema dump ~1.19 MB — brief requires **integral** recoverable backup (data+schema+Storage+functions+configs) + **prove restore** | Complete + prova |
| `OM-A1-3102-ZERO-DEPS` | Need proof zero PROD↔TEST runtime/ops deps | Inventory + negative tests |
| `OM-A1-3102-PIPELINES` | Gate must land on **main delivery line** + CI | Merge + pipeline enforce |
| `OM-A1-3102-SUSPEND` | TEST project still ACTIVE | Ask owner **after** backup validated; pause (not delete); prove old apps cannot talk TEST |

Stripe TEST CredMan inside PROD ≠ Supabase TEST — keep Stripe TEST secrets aimed at PROD webhook.

---

## FORWARD NOW — A2 (financeiro / backend)

| ID | Erro original (short) | Why still open | Action |
|---|---|---|---|
| `OM-A2-3102-LEDGER6` | 6 ledger `error` rows | Annotated in 310.1; still `error=6` — classify **histórico vs ainda reproduzível** | Stop recurrence; do not fake money |
| `OM-A2-3102-ORPHAN-20570` | Stripe TEST orphan PIs **205.70 €** (30) | Documented only; 0 BD hits | Cause + **prevent recurrence** + safe regularização (no invent / no mass wipe) |
| `OM-A2-3102-AUTO-REFUND` | Future auto-refunds | 48fbe3f2 / 0dd0e95e sealed — path must cover **future** cases | Generalize finalize path + regression prova |
| `F-A4-301-003` / `F-A4-301-004` | `batata_live_item_stock` → `live_item_not_found`; FORCE RLS vs broadcasting | Worklist **FAIL_CONFIRMADO** (303) — not matrix rows | Fix stock visibility / RLS opacity |
| `F-A1-301-CPI-DEFAULT-QTY` | CPI `available_qty ?? 1` + `live_item_not_found` | Worklist FAIL_CONFIRMADO | Fix CPI qty + stock linkage |
| `F-A2-3011-002-ORPHAN-PAY` | Cancel leaves CS open; pay without order | FAIL_CONFIRMADO_303 | Close orphan pay path |
| `RT-A2-295-002-RESUME-PAY` | Resume pay dead-end | FAIL_CONFIRMADO_303 | Fix resume / clean path |
| `RT-SESSION-EXPIRE-RESUME` | Session expire/resume | FAIL_CONFIRMADO_303 | Fix |
| `RT-HAND-ENVIADO` | Hand → enviado | FAIL_CONFIRMADO_303 | Fix |
| `F-A2-299-002` | Hand / fulfillment | FAIL_CONFIRMADO_303 | Fix |
| `F-A1-303-HAND-CHAT-PREVIEW` | Hand enviado → `chat_inbox_preview_forbidden` | FAIL_CONFIRMADO_303 | Fix trigger/preview |
| `F-A2-3011-005-DISPUTE-EVIDENCE` | `submit-dispute-evidence` grants | FAIL_CONFIRMADO (aviso 303) | Grants / authz |
| `RT-A2-297-002-STRIPE-SUCCESS-404` · `RT-SUCCESS-URL` · `RT-C3-297-002-CHECKOUT-RETURN-CT` · `F-A4-301-009` · `STRIPE-RETURN-AUTH-CHAT` | Return / success / cancel / chat auth | Matrix FAIL or worklist — still not C3-closed | Prove return URLs on PROD; fix residual 404/soft-404 |
| `RT-A2-2973-CONNECT-SYNC-AFTER-ONBOARD` · `IBAN-CONNECT-TEST` | Connect sync / IBAN | Open | Fix under Stripe TEST |
| `OM-A2-3102-HOLDS` | QA wallets 128.45 + 14.15 `under_review` | Legitimate hold | **Keep** — do not clear for convenience |

Preserve valid 310.1 financial seals (`48fbe3f2` / sister) — do not invent confirm receipt.

---

## FORWARD NOW — A3 (Android / FleaHub / UI)

| ID | Erro original (short) | Why still open | Action |
|---|---|---|---|
| `OM-A3-3102-MANIFEST` | Hub `manifest.json` **404** | 310.1 AVISO | Static ensure on publish |
| `OM-A3-3102-PUBLISH-TREE` | Main `deploy/fleaber_pt` stale vs live | Drift trap | Refresh or quarantine; publish from controlled stage |
| `OM-A3-3102-BUILD-3102` | Need final APK **versionCode 3102** + Hub on both phones | Mission delivery | Bake after A1 tip; install JRK7… + a698f0de; runtime PROD only |
| `F-A3-303-HUB-PRODUCT-NOT-FOUND-ANON` | Hub anon «Artigo não encontrado» | FAIL_CONFIRMADO_303 (worklist) | Fix guest product card on PROD |
| `F-A4-301-007` | Apex `/` 404 | Worklist FAIL_CONFIRMADO | Deploy gap |
| `F-A4-301-008` | robots/sitemap/legal/health 404 | Worklist | Static routes |
| `F-A3-3011-CP-AUTOFILL` | CP não preenche localidade (Hub owner) | FAIL_HUB_PASS_APP | Fix Hub autofill |
| `F-A3-3011-STATUS-CONCLUIDA-PREMATURA` | «Concluída» sem envio | FAIL_CONFIRMADO | Status copy/logic |
| `SEGUIR-BLOQUEAR-DENUNCIAR` | Follow/block/report | FAIL_OWNER_APP | Fix owner app path |
| `AVALIAR-VENDEDOR` | Avaliar vendedor | FAIL_CONFIRMADO | Fix |
| Owner UX residuals | `RT-A3-2973-OWNER-*` still FAIL_ATUAL in matrix | Official open | Smoke; fix if still repro on 3102 |
| Hub assets | `RT-A4-299-027/028/029` | Matrix FAIL_ATUAL | Assetlinks / apex version / hub asset |
| Paridade Android↔Hub | Mission brief | After bake | Cross-check stamps |

---

## HOLD — do not assign as 310.2 code fix

| ID / set | Impediment |
|---|---|
| 7× `RT-D11-*` DPD | Commercial DPD **OFF** / NO-GO |
| `TIPS-RIFA-E2E` (#60) + tip/raffle BLOCKED cluster | **No #60** until Master window |
| `RT-A4-2954-001-FLEABER-COM-SSL` | Owner deferred |
| Disputes HAP with **0** BD samples | Needs real Stripe dispute event — no invent |
| Envio/receção clean sample PARTIAL | DPD OFF + quarantine history |
| QA `under_review` clear | Master only |
| Mass refund 205.70 without policy | Master + A2 safe path only |

---

## 20 suspended retests — disposition (not auto-PASS)

| Sub-bucket | IDs | A4 disposition |
|---|---|---|
| Ficha/login | Hub product anon · login HAP · Hub auth PROV/PARTIAL | **A3 fix** Hub product; others VERIFY after bake |
| Rifa/handle | #60 + 3 BLOCKED | **HOLD** — no #60 |
| Stock titular | F-A4-301-003/004 · RT-F-A4-297-001 | **A2 fix** stock; then VERIFY |
| Edge/pay/wallet | Stripe return cluster · Connect · withdraw · tip pay | **A2 fix** returns/Connect; withdraw careful w/ holds; tip **HOLD** |

---

## What A4 is **not** doing in Phase 1

- No matrix CSV / official C3 state edits  
- No FINAL zip / HANDOFF_C3 refresh (Phase 2)  
- No claiming «corrigido tecnicamente» = closed  
- No C3 mobilize / no #60 / no GO  

**Phase 2** starts only on C1 signal that A1–A3 reports are ready → integrated review + `310.2-C1-FECHO-PENDENCIAS-AUDITORIAS.zip` + SHA + `HANDOFF_C3.md` + `A4_REPORT.md`.

---

## Counts for C1 forward

| Owner | FIX_NOW tickets (approx) | Notes |
|---|---:|---|
| **A1** | 7 ops/isolation | + owner ask for suspend |
| **A2** | ~18 IDs (+ ledger/orphan/refund ops) | Holds kept |
| **A3** | ~12 IDs (+ build 3102) | After A1 tip |
| **HOLD / VERIFY** | remainder of 51+45+16+20 | Not fake-closed |

Mission **cannot** close while FIX_NOW above remain open.
