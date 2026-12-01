# AUDIT_HANDOFF — seed for C3 (other Cursor)

**From:** Mission 307 · A4 independent review (Commander C1)  
**To:** C3 auditor (separate Cursor) — **do not contact from this agent**  
**Baseline claimed:** Hub `304-C1` · APK `3040` · Stripe TEST · DPD comercial OFF · **NO-GO**  
**Last independent audit pack:** ZIP 303 · **Last repair pack:** ZIP 304  
**Seeded:** 2026-12-01 Europe/Lisbon · no secrets

---

## How to use

1. Prefer local ZIPs under `00-fleahub-zips/` (303, 304) + this `307-work/` folder.  
2. Read A4 tables first: `304_RECONCILIATION.csv`, `FINDINGS_RECONCILIATION.csv`, `A4_REPORT.md`.  
3. Do **not** treat C1 “Corrigido” as PASS. Vocabulary: PASS independente | PASS manual proprietário | Verificação técnica C1 | Corrigido aguarda reteste C3 | FAIL | Parcial | …  
4. **Preserve** matrix denominators (927 / FAIL 51 / PARTIAL 45 / BLOCKED 16). No shrinking.  
5. Preserve `LISTA_TRABALHO_3011.csv` row history; update states with evidence, do not delete POR_TESTAR to match placar prose.

---

## Must retest (P0 / money / guest)

| ID / topic | Why |
|------------|-----|
| Guest marketplace ficha anon | 304 GRANT claimed — prove UI |
| Conjuntos claim + phone modal | 304 CPI + modal claimed |
| Cancel unpaid (no money immutable error) | 304 RPC claimed |
| Stripe abandon ≠ eternal pendente | 304 abandon claimed |
| Fresh guest Stripe TEST settle | 302 recovery ≠ new purchase |
| Resume expired / orphan CS | **Still FAIL after 302; 304 did not close** |
| Hand «Encomenda enviada» chat | 304 allowlist claimed |

## Must retest (cycle / UX)

| ID / topic | Why |
|------------|-----|
| Marcar como enviado after label | Claimed |
| `entregue` shows «Entregue» | Claimed map |
| Avaliar CTA clickable | Claimed |
| DPD intermediate phases | **Still FAIL / open** |
| Botões ciclo largura | **Still open agenda** |
| Hub desktop Bloquear/Denunciar | Claimed |
| App ⋮ Bloquear/Denunciar on APK 3040 | 303 FAIL_OWNER_APP |
| Proposta new chat / footer | Parcial |
| Saco «neste live» on GRAVADO + Hub | Parcial / re-FAIL 303 |
| Search «directos gravados» | Claimed copy |
| CP autofill Hub | **Still FAIL Hub** |
| Stripe return destination | **Still open** |
| Cancel notification freshness | **Still FAIL** |

## Needs decision (not just retest)

- Facebook «Ver reservas» vs saco Fleaber — Master + owner (`AGENDA_C1_MASTER_FB_RESERVAS.md`).  
- Stripe return Home vs Mensagens — product expectation.  
- Wallet legacy €37.50 / 18 paid hand inconsistencies — **no mass financial force**.

---

## Manual request — resume #60 Tips / rifas

**Owner pedido #60:** Tips / rifas **em directo** (live).  
**Status:** **ADIADO** in 303 PAINEL / HANDOFF retoma — deferred while C1 repair ZIP prepared.  
**C3 / owner resume:** after P0/P1 retests on APK/Hub 304+, run tips/rifas **in a live** (not only gravado).  
**Note:** Owner #50 established tips/rifas **not** a bug when tested outside live — only #60 in-live remains.

---

## Artefacts for C3 pack

- `00-fleahub-zips/303-C3-AUDITORIA-C1-REPARACAO.zip`  
- `00-fleahub-zips/304-C1-REPARACAO-INTEGRAL-DEFEITOS-REGRESSOES-303.zip`  
- `00-fleahub-zips/307-work/A4_REPORT.md`  
- `00-fleahub-zips/307-work/304_RECONCILIATION.csv`  
- `00-fleahub-zips/307-work/FINDINGS_RECONCILIATION.csv`  
- Continuity: `00-fleahub-zips/307-work/continuity/`  
- Device proof: confirm **versionCode 3040** on TCL/Redmi and live Hub `version.json` stamp `304-C1` (A4 saw files only).  
- Watch **pubspec `+3020` vs APK 3040** mismatch before trusting source tree builds.

---

## Explicit non-goals for C3 handoff consumers

- Do not activate DPD comercial for proofs.  
- Do not reopen soft-hold / €1 min / 40% floor.  
- Do not leave lives active after tests.  
- Do not weaken RLS / stream keys / webhook verify to force green.
