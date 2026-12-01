# OPEN_FINDINGS — snapshot (Mission 307 / A4)

**Updated:** 2026-12-01 Europe/Lisbon · A4 **second-pass** (after A1–A3)  
**Authority:** `FINDINGS_RECONCILIATION.csv` · `304_RECONCILIATION.csv` · `A4_REPORT.md` · `A4_REPORT_SECOND_PASS.md`  
**Rule:** C1 fix ≠ PASS independente · **NO-GO**

## Still blocked / incomplete (cannot call done)

- **Bloqueado apply PROD:** A1 migration dispute grants + cancel notifs (`20261201120000_…`)  
- **Redeploy pending:** `create-payment-intent` (resume fix) · `dpd-tracking-sync` (A2 phases)  
- **Hub republish / Caddy:** search copy · apex `/` bridge · live still may show old search / apex 404 until publish  
- **Tree-split:** A3 clean PR vs dirty product tree (landing/CP/App ⋮ may not be in one build)  
- **Fresh guest Stripe TEST settle** — Necessita humano  
- **Orphan CS pay** — Não testado live  
- **19 hand `pago` stuck** — Necessita humano one-by-one (no mass force)  
- **Wallet legado €37.50** — UI filtered; BD cleanup decision  
- **F-A4-301-003/004** stock/RLS · assorted **RT-*** lista FAILs — omitted by A1–A3  
- **Tips/rifas #60** — **ADIADO** (resume after P0/P1 retests)  
- **FB Ver reservas** — code FB-only (3011); **Necessita decisão** Master to close agenda  

## Corrigido aguarda reteste C3 (304 + 307 code — not PASS)

Guest ficha · conjuntos claim/phone · abandon Stripe · cancel unpaid RPC · hand preview (+ A2 RPC verify) · entregue label · Avaliar · Marcar enviado · **resume expired (A1 code)** · **Stripe → Mensagens (A1)** · **DPD phases (A2)** · **proposta forceNew (A2)** · **botões ciclo (A3)** · **saco dual-count (A3)** · **App ⋮ Builder (A3)** · **CP Hub (A3)** · Hub desktop denunciar · search «Artigos gravados» (A3; ≠ 304 wording)

## Fake-PASS risks (C3 must resist)

- A1 “0 FAIL in scope” ≠ green payments  
- A2 inherit stock PASS ≠ new 307 independent PASS  
- A3 HTTP 200 assetlinks ≠ deep-link E2E  
- “Fixed” in agent tables = code written only  

## Matrix / lista (preserve — do not shrink)

- Matriz: **927** · FAIL **51** · PARTIAL **45** · BLOCKED **16** · PASS_ATUAL **570** · PASS_VALIDO **240**  
- Lista CSV: **119** rows · POR_TESTAR placar drift documented in A4_REPORT (38 vs 69)
