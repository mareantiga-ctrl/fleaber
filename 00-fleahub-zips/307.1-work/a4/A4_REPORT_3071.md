# A4 Report — Mission 307.1 (matrix + integrated review + pack lead)

**Agent:** A4 · pack lead · Commander C1  
**When:** 2026-12-01 ~19:10 Europe/Lisbon  
**NO-GO** · Stripe TEST · DPD comercial OFF · **Do not mobilize C3**  
**Next C3 manual when mobilized:** **#60 tips/rifas em directo** (numbering preserved)

---

## 1. Matrix reconciliation (927 → **944**)

| Fact | Value |
|------|------:|
| On-disk `docs/.../MATRIZ_MESTRA_FLEABER.csv` | **927** (stamp mission **299**) |
| On-disk `PAINEL_SUMMARY.json` | still **927** / mission 299 |
| Mission 301 novas (`fase4_overlay_novas.json`) | **+17** |
| **Cumulative expected** | **944** |
| A4 proposed CSV | `MATRIZ_MESTRA_PROPOSTA_944.csv` (**944**, `match_944=true`) |
| `docs/cobertura-fleaber/data/` touched by A4? | **No** (C3 consolidates per protocolo) |

### Proposed 944 estado counts

| Estado | Count |
|--------|------:|
| PASS_ATUAL | 573 |
| PASS_VALIDO | 240 |
| PASS_PROVISORIO | 6 |
| FAIL_ATUAL | **62** |
| PARTIAL | **45** |
| BLOCKED | **16** |
| ADIADO | **2** |
| **Total** | **944** |
| Pass pleno (ATUAL+VALIDO) | 813 → **86.12%** on 944 |

**Diff explanation:** 301 C3 deferred writing `data/` («só C3 consolida, adiado pré-ZIP»). Effective denominators in 301/301.1 painéis already used **N=944**; A4 307 reports wrongly cited 927 alone — corrected here without shrinking PARTIAL/BLOCKED.

**Preserved:** worklist CSV **119** rows (`LISTA_TRABALHO_3011.csv`); owner intervention numbers **#1–#61**; next manual **#60**.

Evidence: `PAINEL_SUMMARY_3071.json`, `a4/build_matriz_proposta_944.py`.

---

## 2. Integrated tree transversal (after A1–A3 307 ops)

Source: `a4/INTEGRATED_TREE_MATRIX.csv` + hash compare A1↔main.

| Fix | Main (A2 branch) | A1 WT | A3 WT | Note |
|-----|------------------|-------|-------|------|
| Stripe → Mensagens | Present | Present | — | nav hashes **equal** A1=main |
| Wallet legacy filter | Present | Present | — | hashes **equal** |
| A1 dispute/cancel mig file | Present | Present | absent on a3/a4 WT | **Applied PROD** (`A1_MIG_DISPUTE_CANCEL_APPLY.json`) |
| A2 DPD mig + `dpd_phase` cols | Present | — | — | **Cols in PROD** (SQL probe) |
| FB filter / saco dual / cycle CTA | Present | — | Present | |
| Search «Artigos gravados» | Present main | ABSENT clean a3 | ABSENT | Confirms A3 tree-split risk for clean PR |
| Apex `index.html` | Present main | ABSENT a1/a4 | Present a3 | **Live apex still HTTP 404** |
| pubspec | **`1.0.0+3071`** main | +2048 stale WT | +2048 | Version bump on product tree |
| CPI `create-payment-intent` | Differs hash vs A1 | A1 has extra resume paths | — | Both have `sessions.retrieve`; **deploy log empty** |

**Integration verdict:** Product main tree holds most 307 hunks; A1 payments merged for nav/wallet; CPI still diverges A1↔main; Hub live stamp still **304-C1**; apex **404**; CPI/Hub publish proofs incomplete.

---

## 3. Ops proofs (what is / isn’t done)

| Step | Status | Proof |
|------|--------|-------|
| Apply A1 dispute/cancel mig | **Done** | `provas/A1_MIG_DISPUTE_CANCEL_APPLY.json` + SQL grants `service_role` INSERT/SELECT/UPDATE on uploads; cancel fn present |
| Verify A2 DPD mig | **Done** | SQL `dpd_phase`, `dpd_transit_at`, `dpd_pickup_at` present |
| Redeploy CPI | **Claimed OK** | `provas/A1_CPI_DEPLOY_OK.txt` = `ok` (`.log` empty — weak proof; C3 should smoke resume) |
| Redeploy dpd-tracking-sync | **Unproven** this pack | no deploy log; DPD **mig/cols/triggers** verified (`a2-provas/A2_3071_DPD_MIG_VERIFY.json`) |
| Hub publish | **Incomplete** | live `version.json` still 304-C1; apex still 404 |
| Apex / Caddy | **FAIL live** | `https://fleaber.pt/` → **404** |
| Unified APK 307.1 + TCL install | **Not proven by A4** | pubspec +3071 on tree; device claim historically A3; no new install log here |
| Guest Stripe full cycle | **Não testado** | Necessita humano Pay |

---

## 4. Omitted / inherited findings — investigation

Evidence: `provas/A4_3071_SQL_OMITTED_PROBE.json` + 301 FINDINGS_A4.json + lista 119.

| ID | Result 307.1 A4 | Classification |
|----|-----------------|----------------|
| **F-A4-301-003** | 5/5 `batata_live_item_stock` samples → `live_item_not_found`; 44 rows `quantity>0`; 0 on live-status lives | **FAIL** still open — opacity / visibility |
| **F-A4-301-004** | FORCE RLS ↔ stock: function selects `live_items` then returns not_found despite IDs existing under probe role → RLS/visibility coupling | **FAIL** still open (same cluster as 003) |
| **F-A1-301-CPI-DEFAULT-QTY** | Tied to stock opacity (`?? 1` / not_found path) | **FAIL** / needs CPI+stock fix + redeploy proof |
| **RT-A2-297-004** | Alias of hand enviado cluster (= F-A2-299-002); 304 allowlist + A2 RPC verify earlier; hand_pago count now **15** (was 19) | **Corrigido aguarda reteste C3** / residual hand list **Necessita humano** one-by-one |
| **RT-A2-2973-*** (guest PI / guest settle family) | Fresh guest E2E still missing | **Não testado** / Necessita humano |
| **RT-A4-2954-005** | Legacy timestamps / zero `amount_paid_cents` on paid-like statuses: probe **10** orders; wallet ghosts documented by A1 (`A1_WALLET_LEGACY_3750.json`, 3×12.5€) | **FAIL/Parcial** — UI filter ≠ reconciliation; **no mass force** |
| **RT-A4-2931-HUB-MSG-PII** | Not re-closed; prior 301.1: broadcast writes buyer name | **FAIL** open — needs code mask + retest |
| Orphan CS pay/refund | CPI paths exist; live orphan cycle not run | **Não testado** |
| Apex F-A4-301-007 | Live 404 | **FAIL deploy** until publish |
| FB Ver reservas | Code FB-only vs Abrir saco omnichannel — aligns 3011 design | **Corrigido aguarda reteste**; escalate only if Master rejects |

**Fake-PASS risk:** do not treat mig-applied or code-present as PASS independente.

---

## 5. Continuity + C3 handoff updates

Updated under `307.1-work/continuity/` + pack `AUDIT_HANDOFF_3071.md`:
- Matrix **944** denominators  
- Worklist **119**  
- Next manual **#60**  
- Blockers: CPI/Edge redeploy proof, Hub publish, apex, APK install, guest E2E, stock 003/004, PII, legacy wallet decision  

**Do not mobilize C3** from this agent.

---

## 6. Pack (FINAL after A1+A2+A3 relaunch)

`00-fleahub-zips/307.1-C1-FECHO-OPERACIONAL-INTEGRAL-307.zip` (+ `.sha256`)

### Intake addendum (replacement A4 `bc-3cee357f`, ~19:45 Lisbon)

| Agent | Folded |
|-------|--------|
| A1 | Guest settle **PASS** `65a3bde8…` 3.28 € · return→Mensagens PR #7 **Corrigido aguarda Hub/C3** |
| A2 | PR #6 re-verify · hand 0 · DPD QA PASS ×2 |
| A3 | Hub **307.1-C1** live · apex 200 · APK 3071 **FAIL** · TCL 3040 |

Bottom line: **NO-GO.** Matrix 944 in pack. Guest settle observed; return UX + APK 3071 still open. Stock opacity **still FAIL**. Do not mobilize C3.
