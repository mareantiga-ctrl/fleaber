# A1 — Payments & financial security (Mission 307)

**Agent:** A1 · `bc-72c89394-1f12-57ec-b7cb-468acd47c4c7`  
**Branch / worktree:** `cursor/a1-payments-307-c4c7` · `C:\Users\Casa\Desktop\Fleaber\fleaber-a1-307`  
**When:** 2026-12-01 (Europe/Lisbon)  
**Rules:** NO-GO comercial · Stripe TEST only · DPD comercial OFF · no secrets · no DNS/email/LIVE · no destructive reset  
**Device:** TCL `JRK7AINR9DIJEQ8P` **not used** (held by A3 `DEVICE_CLAIM_A3.txt`)

---

## Baseline verified (local artefacts)

| Check | Result | Evidence |
|-------|--------|----------|
| Repo path | OK | `C:\Users\Casa\Desktop\Fleaber\fleaber` |
| Hub stamp | `304-C1` / build `3040` | `deploy/fleaber_pt/version.json` |
| APK 3040 claimed | SHA in 304 pack | `00-fleahub-zips/307-work/extract-304/provas/apk_sha256.txt` |
| pubspec versionCode | **+3020** (contradiction vs APK 3040) | `pubspec.yaml` — A4 O-304-21 |
| DPD comercial | OFF | `deploy/dpd_ovh_proxy/00-ESTADO-OPERACIONAL.md` (`OPS_DPD_COMMERCIAL_GO=0`) |
| Stripe | TEST policy (admin defaults test) | no LIVE changes |
| 303 / 304 ZIPs | indexed + extracted | `307-work/extract-303`, `307-work/extract-304` |
| Supabase MCP | **BLOCKED for SQL** | Auth OK; tool catalog only `mcp_auth` — no `execute_sql` |

A C1 fix is **never** automatic independent PASS.

---

## Scope findings — reconciliation

| Finding | 304 claim | A1 root cause | A1 action 307 | Classification |
|---------|-----------|---------------|---------------|----------------|
| F-A3-303-HUB-PRODUCT-NOT-FOUND-ANON | GRANT `batata_is_admin` anon | Admin policy evaluated fn without EXECUTE for anon | Code/mig present (304); **no live retest** (MCP/device) | Corrigido aguarda reteste C3 |
| F-A3-303-CONJUNTOS-MISSING-CLAIM | CPI `lineQuotes` + bag_lines | Bundle claim omitted lines | Present in CPI (304); awaits E2E | Corrigido aguarda reteste C3 |
| F-A3-303-CONJUNTOS-INVALID-PHONE | Modal `ensureCheckoutReady` | Toast 2s UX | Present (304); DPD phone rule intentional | Corrigido aguarda reteste C3 / Intencional comprovado (phone for casa) |
| F-A3-303-CHECKOUT-ABANDON-PENDENTE | nav abandon + cancel RPC | Back Stripe left unpaid hold | Present (304 nav + RPC) | Corrigido aguarda reteste C3 |
| F-A2-303-CANCEL-PATCH-CS / CANCEL-UI-MONEY | RPC cancel unpaid | JWT null CS → money immutable | Present (304); immutability preserved | Corrigido aguarda reteste C3 |
| **F-A2-303-RESUME-EXPIRED** | **Not closed in 304** | Idempotency cache returns dead `cs_` still marked open | **Fixed:** live `sessions.retrieve` after create + rotate key + clear dead claim | Corrigido aguarda reteste C3 |
| **F-A2-303-DISPUTE-PERSIST** | Partial (disputes OK; uploads fail) | Missing `service_role` grants on `stripe_dispute_evidence_uploads` | **Migration** `20261201120000_c1_307_a1_dispute_cancel_notif_batata.sql` | Corrigido aguarda apply+reteste / **Bloqueado apply PROD** |
| **F-A3-303-STRIPE-RETURN-HOME** | Open P2 in 304 | Fallback / unpaid settle → Home | **Fixed:** Mensagens (`HubAccountRoutes.openMensagens`) instead of Home | Corrigido aguarda reteste C3 |
| **F-A3-303-CANCEL-NOTIF-MISSING** | Not delivered | Cancel only **deleted** pending notifs; no fresh insert | **Migration** emit cancel buyer/seller notifs with new dedupe keys | Corrigido aguarda apply+reteste / **Bloqueado apply PROD** |
| **F-A2-3011-004 wallet €37.50** | Net formula PASS 303; ghost legacy | 3 legacy rows without payment authority inflate pending | **UI filter** in `wallet_retained_orders.dart` (no mass force) | Verificação técnica C1 · legado **Necessita humano** if still in BD |
| F-A2-299-001 fresh guest settle | Recovery ≠ fresh | Needs human Stripe TEST pay | Not executed (no device / owner Pay) | Não testado / **Necessita humano** |
| Refunds / orphan pay / webhooks | 304 code paths | Orphan refund code present; live orphan not run | No LIVE; no orphan pay executed | Parcial / Não testado |
| Financial immutability | Preserved | Cancel via DEFINER RPC + GUC | Not weakened | Intencional comprovado |

---

## Code changes (this mission)

1. `supabase/functions/create-payment-intent/index.ts` — resume expired: live retrieve + openretry  
2. `lib/flutter_flow/nav/nav.dart` — Stripe success → Mensagens (not Home)  
3. `lib/wallet/wallet_retained_orders.dart` — exclude Seguro Fleaber retained without `amount_paid_cents` / PI  
4. `supabase/migrations/20261201120000_c1_307_a1_dispute_cancel_notif_batata.sql` — dispute upload grants + cancel notifs  

Shared edit announce: `00-fleahub-zips/307-work/A1_SHARED_EDIT_ANNOUNCE.txt`

---

## Counts (A1 scope)

| Class | Count | Notes |
|-------|------:|-------|
| PASS independente | **0** | Policy: C1 fix ≠ independent PASS |
| Corrigido aguarda reteste C3 | **9** | Includes 304-delivered + 307 new code |
| Bloqueado (apply PROD / MCP SQL) | **2** | Dispute grants + cancel-notif migration not applied via MCP |
| Não testado / Necessita humano | **2** | Fresh guest E2E; Stripe Hosted Pay button |
| Necessita humano (ledger legado) | **1** | €37.50 ghost rows — display filtered; BD cleanup decision |
| FAIL (still open unrepaired) | **0** in A1 code scope after this pack | Resume/return/dispute/cancel-notif addressed in code |
| Intencional comprovado | **2** | Money immutability; DPD phone for casa; flags NO-GO |

---

## Blockers (isolated — Master Control / owner)

1. **Supabase MCP:** authenticated but only `mcp_auth` exposed — cannot `execute_sql` to verify/apply PROD grants or wallet ledger.  
2. **Apply migration** `20261201120000_c1_307_a1_dispute_cancel_notif_batata.sql` to production (bpmpkzwnrbmuqnhgdscf) + redeploy `create-payment-intent`.  
3. **Owner / C3 retests:** guest ficha, conjunto pay, abandon Stripe, cancel unpaid, resume after expire, Stripe return → Mensagens, cancel notif fresh, dispute evidence upload.  
4. **Fresh guest Stripe TEST** charge (card) — Necessita humano.  
5. **Legacy wallet €37.50 rows** (seller `06ed6f36`) — decision only; no mass financial force.  
6. **TCL device** held by A3 — A1 skipped device APK confirm.

---

## Evidence paths

- 303 findings: `00-fleahub-zips/307-work/extract-303/` (+ A2/A4 extracts)  
- 304 pack: `00-fleahub-zips/307-work/extract-304/RELATORIO_DONO_304.md`, `PROVAS_P0.md`  
- A2 303 resume/dispute: `tool/reports/mission-303/A2/RELATORIO_A2_303.md`  
- Reconciliation CSVs: `00-fleahub-zips/307-work/304_RECONCILIATION.csv`, `FINDINGS_RECONCILIATION.csv`  
- This report: `00-fleahub-zips/307-work/A1_REPORT.md`
