# AUDIT_HANDOFF — for C3 (other Cursor)

**From:** Mission 307 · A4 (independent + second-pass) · Commander C1  
**To:** C3 auditor (separate Cursor) — **do not contact from this agent**  
**Baseline:** Hub live `304-C1` · APK TCL **3040** (A3) · Stripe TEST · DPD comercial OFF · **NO-GO**  
**Packs:** ZIP 303 (last independent audit) · ZIP 304 (repair) · ZIP **307** (this continuity + agent work)  
**Updated:** 2026-12-01 Europe/Lisbon · no secrets

---

## How to use

1. Start with `RELATORIO_EXECUTIVO_DONO_307.md` (PT simple) + `A4_REPORT.md` + `A4_REPORT_SECOND_PASS.md`.  
2. Tables: `304_RECONCILIATION.csv`, `FINDINGS_RECONCILIATION.csv`, `A2_FINDINGS_RECONCILIATION.csv`.  
3. Agent reports: `A1_REPORT.md` … `A4_REPORT.md`. **C1 “Corrigido” ≠ PASS.**  
4. **Preserve** matrix: 927 / FAIL 51 / PARTIAL 45 / BLOCKED 16 / PASS_ATUAL 570 / PASS_VALIDO 240.  
5. Preserve `LISTA_TRABALHO_3011.csv` history (119 rows).

---

## Must apply / publish before trusting UI (blockers)

1. Apply A1 migration `20261201120000_c1_307_a1_dispute_cancel_notif_batata.sql` to PROD.  
2. Redeploy Edge: `create-payment-intent` (resume) · `dpd-tracking-sync` (phases).  
3. Hub republish + Caddy/apex `index.html` (search copy, apex `/`).  
4. Single APK build that includes **all** A1–A3 hunks (watch A3 tree-split).  
5. Confirm `pubspec` versionCode matches device (today source often `+3020` vs APK 3040).

---

## Must retest (P0 / money)

| Topic | Why |
|-------|-----|
| Guest ficha anon | 304 GRANT — prove UI |
| Conjuntos claim + phone modal | 304/307 |
| Cancel unpaid (no money immutable error) | 304 RPC |
| Abandon Stripe ≠ eternal pendente | 304 |
| **Resume after expire → new open session** | **A1 307 code — retest** |
| Fresh guest Stripe TEST settle | Still Necessita humano |
| Orphan CS pay / refund | Ainda Não testado |
| Hand «Encomenda enviada» | 304 allowlist + A2 RPC verify — device E2E |

## Must retest (cycle / UX)

| Topic | Why |
|-------|-----|
| Marcar enviado · Entregue label · Avaliar | 304 |
| **DPD phases** Aceite→Trânsito→Ponto→Entregue | **A2 307 — QA ordered events** |
| Botões ciclo largura | A3 |
| Hub desktop + **App ⋮** Bloquear/Denunciar | 304 + A3 Builder |
| Proposta → chat novo + Mensagens | A2 |
| Saco «0 neste live · N no saco» | A3 |
| Search label after Hub republish | A3 «Artigos gravados» |
| CP autofill Hub | A3 |
| **Stripe return → Mensagens** | **A1 307** |
| Cancel notif freshness | A1 mig — after apply |

## Needs decision / human (not only retest)

- **Master:** FB «Ver reservas» agenda — ratify 3011 FB-only or override.  
- **19 hand `pago` stuck** — unstick one-by-one; no mass force.  
- **Wallet legado €37.50** — BD cleanup decision (UI already filters).  
- Stock/RLS **F-A4-301-003/004** + residual **RT-*** — still open / out of 307 closes.  

---

## Manual request — resume #60 Tips / rifas

**Owner #60:** Tips / rifas **em directo** (live).  
**Status:** **ADIADO** — not worked by A1–A3 (correct).  
**Resume:** after P0/P1 retests on unified APK/Hub 307+, run tips/rifas **in a live**.  
Owner #50: outside live is **not** a bug.

---

## Fake-PASS risks for C3

- Do not treat A1 “0 FAIL in scope”, A2 inherited stock PASS, or A3 HTTP 200 as commercial PASS.  
- Do not shrink matrix FAIL/PARTIAL/BLOCKED.  
- Incomplete cycles without BD + both surfaces = not PASS.

---

## PRs

| # | Agent | URL |
|---|-------|-----|
| 1 | A4 | https://github.com/mareantiga-ctrl/fleaber/pull/1 |
| 2 | A1 | https://github.com/mareantiga-ctrl/fleaber/pull/2 |
| 3 | A3 | https://github.com/mareantiga-ctrl/fleaber/pull/3 |
| 4 | A2 | https://github.com/mareantiga-ctrl/fleaber/pull/4 |

## Non-goals

No DPD comercial · no soft-hold / €1 / 40% · no live streams left on · no RLS weaken · no secrets in packs.
