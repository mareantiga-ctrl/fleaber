# A2 Report — Mission 307.1 (Logistics hand & DPD close)

**Agent:** A2 (replacement session `bc-8093a4cc`) · Commander C1 · Fleaber Mission 307.1  
**Machine:** Windows DESKTOP-7V43EAE  
**Repo:** `C:\Users\Casa\Desktop\Fleaber\fleaber`  
**Branch:** `cursor/a2-3071-logistics-close-ec44`  
**When:** 2026-12-01 ~19:25 Europe/Lisbon (replacement re-verify + 2nd QA cycle)  
**Prior session:** completed same scope ~19:09; this session continues from disk — **did not redo** `A2_OPS_ACCESS_FOR_A1.md`  
**Policy:** NO-GO · Stripe TEST · DPD comercial OFF · no mass financial force · 300.1 reservation policy untouched  

Reuse: `00-fleahub-zips/307-work/` + PR #4 work.

---

## 0. SQL / migration access — resolves A1 contradiction

| Claim | Truth |
|-------|--------|
| A1: «Supabase MCP BLOCKED for SQL» | **Correct for MCP** — catalog often only exposes `mcp_auth`; no `execute_sql`. |
| A2 applied DPD mig in 307 | **Also correct** — via **CredMan + psycopg2 pooler**, not MCP. |

**Authorized C1 path (documented for A1 — unchanged this turn):**

1. Windows Credential Manager target `FleaberProdPostgres`
2. Helper already in tree: `tool/reports/mission-302/_dump_chat_guard.py` (PowerShell CredRead → stdout)
3. Connect: `aws-1-eu-west-1.pooler.supabase.com:5432` / `postgres.bpmpkzwnrbmuqnhgdscf` / SSL require
4. Apply SQL with `psycopg2` + `autocommit=True`
5. Edge: `tool/deploy_edge_functions_safe.ps1 -ProjectRef bpmpkzwnrbmuqnhgdscf -Functions …`

Full handoff for A1: `00-fleahub-zips/307.1-work/A2_OPS_ACCESS_FOR_A1.md`  
(no secrets; same method as missions 302–304)

---

## 1. DPD migration verify (PROD) — re-confirmed

| Check | Result |
|-------|--------|
| Columns `dpd_phase`, `dpd_transit_at`, `dpd_pickup_at` | Present (3) |
| Triggers notify_dpd_phase / notify_shipping_cycle / stamp_dpd_labeled | Present (3), enabled `O` |
| Preview allowlist «Em trânsito» forged | `false` |

Evidence: `a2-provas/A2_3071_DPD_MIG_VERIFY.json` · `a2-provas/A2_3071_REVERIFY_REPLACEMENT.json`

---

## 2. Redeploy `dpd-tracking-sync`

```text
tool/deploy_edge_functions_safe.ps1 -ProjectRef bpmpkzwnrbmuqnhgdscf -Functions dpd-tracking-sync
→ OK (prior session; Deployed Functions · script size ~122 kB)
```

DPD comercial remains OFF; sync still gated by `DPD_TRACKING_SYNC_ENABLED` env. Redeploy ships phase-aware code from Mission 307. **Not re-redeployed** this replacement turn (already on PROD).

---

## 3. Nineteen hand/`pago` — individual investigation + fix

**Method:** classify each row → call `batata_seller_mark_hand_enviado` **once per order** with seller JWT simulation.  
**Not** `UPDATE orders SET status='enviado' WHERE …` mass force.  
**Not** money-column edits.

| Metric | Value |
|--------|------:|
| Investigated | 19 |
| Classified safe (paid consistent, no refund, stuck pago, no completed card) | 19 |
| Fixed → `enviado` via RPC | **19** |
| Failed | **0** |
| Remaining hand/`pago` | **0** |
| Replacement spotcheck (all 19 still `enviado`) | **19/19** |

Evidence:
- `a2-provas/A2_3071_HAND_PAGO_CLASSIFY.json` (historical classify of the 19)
- `a2-provas/A2_3071_HAND_PAGO_FIX_RESULTS.json` (per-order RPC)
- `a2-provas/A2_3071_REVERIFY_REPLACEMENT.json` (`fixed_19_spotcheck`)
- `a2-provas/A2_3071_POSTCHECK.json` (`hand_pago_remaining: 0`)

Note: `a2_verify_dpd_and_hands.py` now **preserves** historical classify when backlog is already 0 (writes `A2_3071_HAND_PAGO_BACKLOG_NOW.json` instead of wiping).

---

## 4. Full DPD QA ordered cycle (×2)

### 4a. Prior session cycle

Order: `99ddab35-d21a-4173-aa9a-1e91215ddf7d` · `ops_dpd_mode=qa` · comercial OFF  
Evidence kept: `a2-provas/A2_3071_DPD_QA_ORDERED_CYCLE_PRIOR.json`  
**Verdict:** `PASS_ORDERED_CYCLE` (still persisted on PROD: `entregue` / `delivered` + 5 notifs)

### 4b. Replacement session cycle (fresh)

Order: `44bed8e6-5a33-4149-a6eb-719b349cbcdb` · `ops_dpd_mode=qa` · comercial OFF

| Step | status | dpd_phase | Notifs observed |
|------|--------|-----------|-----------------|
| accept | enviado | accept | `reservation_order_shipped` + `dpd_accepted` |
| transit | enviado | transit | `dpd_in_transit` |
| pickup | enviado | pickup | `dpd_at_pickup` |
| entregue | entregue | delivered | `reservation_order_completed` |

**Verdict:** `PASS_ORDERED_CYCLE`  
Chat: `reservation_order_completed` card present → Avaliar CTA path ready in app (`avaliacao_ready_bd: true`).  
Device Avaliar click still **Corrigido aguarda reteste C3** (no TCL claim this turn).

Evidence: `a2-provas/A2_3071_DPD_QA_ORDERED_CYCLE.json` (= replacement run) · `A2_3071_DPD_QA_ORDERED_CYCLE_REPLACEMENT.json` · `A2_3071_POSTCHECK.json`

---

## 5. Classification updates (A2)

| Item | Status |
|------|--------|
| SQL access contradiction | **Resolvido** (documentado; not redone) |
| DPD mig on PROD | **Verificação técnica C1** (re-confirmed) |
| `dpd-tracking-sync` redeploy | **Verificação técnica C1** (prior session) |
| 19 hand pago | **Corrigido** (individual RPC) · spotcheck 19/19 · E2E seller UI still C3 |
| DPD intermediate cycle + notifs | **Verificação técnica C1** · `PASS_ORDERED_CYCLE` ×2 |
| Avaliar after entregue | BD ready · **Corrigido aguarda reteste C3** (device) |
| Active lives | **0** |

---

## 6. Shared with A1

- Ops doc: `A2_OPS_ACCESS_FOR_A1.md` (apply dispute/cancel-notif mig without MCP SQL) — **unchanged this turn**
- Same CredMan + pooler + `deploy_edge_functions_safe.ps1` for CPI redeploy

---

## 7. Evidence index

| Path | Content |
|------|---------|
| `00-fleahub-zips/307.1-work/A2_REPORT.md` | This report |
| `00-fleahub-zips/307.1-work/A2_OPS_ACCESS_FOR_A1.md` | SQL/mig/edge ops (prior; not rewritten) |
| `00-fleahub-zips/307.1-work/a2-provas/A2_3071_DPD_MIG_VERIFY.json` | Mig verify |
| `00-fleahub-zips/307.1-work/a2-provas/A2_3071_HAND_PAGO_CLASSIFY.json` | Per-order classify (19) |
| `00-fleahub-zips/307.1-work/a2-provas/A2_3071_HAND_PAGO_FIX_RESULTS.json` | Per-order RPC fixes |
| `00-fleahub-zips/307.1-work/a2-provas/A2_3071_DPD_QA_ORDERED_CYCLE_PRIOR.json` | First ordered cycle |
| `00-fleahub-zips/307.1-work/a2-provas/A2_3071_DPD_QA_ORDERED_CYCLE.json` | Fresh ordered cycle (replacement) |
| `00-fleahub-zips/307.1-work/a2-provas/A2_3071_DPD_QA_ORDERED_CYCLE_REPLACEMENT.json` | Copy of fresh cycle |
| `00-fleahub-zips/307.1-work/a2-provas/A2_3071_REVERIFY_REPLACEMENT.json` | PROD re-verify + 19 spotcheck |
| `00-fleahub-zips/307.1-work/a2-provas/A2_3071_POSTCHECK.json` | Backlog 0 + avaliação BD |

---

## 8. Remaining (isolated)

1. C3/device: Avaliar CTA on cycle order after APK with phase UI  
2. A1: apply dispute/cancel-notif mig via CredMan path (unblocked)  
3. Edge CPI redeploy is A1 scope (shared method documented)  
4. NO-GO unchanged · DPD comercial stays OFF  
