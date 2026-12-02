# A4 Report — SECOND PASS (after A1–A3)

**Label:** SECOND-PASS · not a replacement of the independent draft  
**Independent baseline:** `A4_REPORT.md` (pre-sibling)  
**Siblings read:** `A1_REPORT.md` (PR #2) · `A2_REPORT.md` (PR #4) · `A3_REPORT.md` (PR #3)  
**When:** 2026-12-01 ~18:50 Europe/Lisbon  
**Verdict remains:** **NO-GO** · **0 PASS independente** across A1–A4 · matrix denominators **unchanged**

---

## Method

1. Kept independent 304/findings tables as baseline.  
2. Diffed every HANDOFF 304 obligation + every FINDINGS/inherited row against A1–A3 claims.  
3. Flagged **omissions**, **conflicts**, **fake-PASS risk**, **incomplete cycles**.  
4. Did **not** upgrade any item to PASS independente.

---

## Scoreboard after 307 agent work (A4 cross-cut)

| Bucket | Independent (pre) | After A1–A3 (A4 judgment) | Notes |
|--------|-------------------:|--------------------------:|-------|
| PASS independente | 0 | **0** | Policy holds |
| Corrigido aguarda reteste C3 | 11 | **~22** | 304 leftovers + 307 code claims |
| Bloqueado (apply/publish/redeploy) | 0 | **4+** | A1 mig PROD; CPI/Edge redeploy; Hub republish; apex publish |
| FAIL unrepaired code | 7 | **~3 residual tech** | Stock RLS F-A4-301-003/004; assorted RT-*; orphan pay unproven |
| Necessita humano / decisão / Adiado | 4 | **5+** | Guest pay; wallet legado; 19 hand pago; Master FB optional; **#60** |
| Parcial / tree-split risk | 4 | **yes** | A3 clean PR vs dirty product tree |

Matrix (preserve): **927** · FAIL **51** · PARTIAL **45** · BLOCKED **16** · PASS_ATUAL **570** · PASS_VALIDO **240**.

---

## 304 obligations — second-pass (omit nothing)

| Obl. | Topic | Independent | After A1–A3 | A4 flag |
|------|-------|-------------|-------------|---------|
| O-01 | Guest ficha anon | Corrigido aguarda C3 | Same (A1) | Incomplete cycle — no live retest |
| O-02 | Conjuntos claim | Corrigido aguarda C3 | Same (A1) | Incomplete cycle |
| O-03 | Hand chat trigger | Corrigido aguarda C3 | A2 **Verificação técnica** + rollback OK | Still needs device E2E; 19 hand `pago` human |
| O-04 | Cancel unpaid money | Corrigido aguarda C3 | Same (A1) | OK claim |
| O-05 | Abandon Stripe | Corrigido aguarda C3 | Same (A1) | OK claim |
| O-06 | Resume / orphan | **FAIL** (304 silent) | A1: resume **code fixed**; orphan pay **Não testado** | **Conflict resolved partially** — resume ≠ orphan closed |
| O-07 | Phone modal | Corrigido aguarda C3 | A1 (+ intencional phone casa) | OK |
| O-08 | DPD intermediate phases | **FAIL** | A2: `dpd_phase` mig **applied prod** + UI | **Upgraded to Corrigido aguarda C3** · Edge redeploy + QA cycle still open |
| O-09 | entregue→Entregue | Corrigido aguarda C3 | A2 hardened | OK |
| O-10 | Avaliar CTA | Corrigido aguarda C3 | A2 confirmed present | OK |
| O-11 | Marcar enviado | Corrigido aguarda C3 | A2 confirmed | OK |
| O-12 | Botões largos | **FAIL** | A3 constrain maxWidth 300 | **Upgraded** Corrigido aguarda C3 · needs device |
| O-13 | Proposta chat antigo | Parcial | A2 forceNew + Mensagens nav | **Upgraded** Corrigido aguarda C3 |
| O-14 | FB Ver reservas | Necessita decisão | A3 recovered 3011 FB-only filter | **Conflict:** A3 treats as fixed design; A4 keeps **Necessita decisão** until Master ratifies (or explicitly closes agenda) |
| O-15a | Denunciar Hub | Corrigido aguarda C3 | A3 verification only | OK |
| O-15b | Denunciar App | Parcial | A3 Builder fix (product tree) | **Tree-split risk** — may be missing from clean PR #3 |
| O-16 | Stripe return Home | **FAIL** | A1 → Mensagens | **Upgraded** Corrigido aguarda C3 · owner expectation addressed in code |
| O-17 | Saco neste live | Parcial | A3 dual-count | **Upgraded** Corrigido aguarda C3 |
| O-18 | Cancel notif | **FAIL** | A1 migration | **Bloqueado apply PROD** |
| O-19 | Search copy | Corrigido (304 «directos gravados») | A3 → **«Artigos gravados»** + Hub republish | **Conflict with 304 claim text** — different copy; live Hub still old string |
| O-20 | CP autofill Hub | **FAIL** | A3 code | Corrigido aguarda C3 · **tree-split** / republish |
| O-21 | APK/Hub baseline | Parcial | A3: TCL **3040** confirmed; Hub live **304-C1**; pubspec still +3020 | Device APK confirmed by A3; source drift remains |
| O-22 | Tips/rifas #60 | Adiado | **Omitted by A1–A3** (correct deferral) | Still **Adiado** — must stay on handoff |
| O-23 | Fresh guest settle | Não testado | A1 Necessita humano | Still open |
| O-24 | Flags NO-GO | Intencional | All agents preserved | OK |

---

## Findings / inherited — omissions & conflicts

### Covered by 307 agents (code/verify only)

Resume (A1), Stripe return (A1), cancel notif mig (A1 blocked apply), dispute uploads mig (A1 blocked), wallet UI filter (A1), DPD phases (A2), proposta (A2), hand RPC verify (A2), botões (A3), FB filter (A3), saco dual-count (A3), search (A3), App ⋮ (A3), CP (A3), apex bridge (A3).

### Still omitted / unrepaired in 307 technical deliveries

| ID | Issue |
|----|-------|
| F-A4-301-003 / F-A4-301-004 | live_item stock / FORCE RLS — **no A1–A3 action** |
| RT-A2-297-004, RT-A2-2973-*, RT-A4-2954-005, RT-A4-2931-HUB-MSG-PII, F-A1-301-CPI-DEFAULT-QTY | lista FAIL rows — **not in 307 agent scopes claimed closed** |
| Orphan CS pay path | A1: code present historically; **live orphan not run** |
| #60 tips/rifas live | Explicitly deferred — must not disappear |
| 19 hand `pago` stuck | Documented; **Necessita humano** one-by-one |

### Fake-PASS risks (label clearly)

1. **A1 “FAIL = 0 in A1 code scope”** — easy to misread as “payments green”. Reality: **0 PASS independente**; several items Bloqueado/Não testado.  
2. **A2 “PASS (technical, inherit 303 A1)”** on stock concurrency — inheritance is allowed as Verificação técnica, **not** new independent PASS for 307.  
3. **A3 “PASS HTTP” on assetlinks** — HTTP 200 ≠ deep-link install/open E2E.  
4. **Words “Fixed:” in A1 table** — mean code written; A4 classifies all as Corrigido aguarda reteste / Bloqueado.  
5. **Split product tree (A3)** — clean PR may lack landing/CP/denunciar App hunks that exist only on dirty checkout → **incomplete cycle / false delivery risk** until merged into one build.

### Incomplete cycles (must stay open for C3)

- Any money path without Stripe TEST owner Pay + BD settle proof  
- DPD without ordered QA events accept→transit→pickup→delivered on device  
- Hub UX without **republish** (search still old in live `main.dart.js`; apex still 404 until publish)  
- A1 migration not applied to PROD; CPI + `dpd-tracking-sync` redeploy not verified  
- App ⋮ / CP / search need **one** APK+Hub that contains all hunks

---

## Conflicts between siblings (A4 arbitration)

| Topic | Conflict | A4 call |
|-------|----------|---------|
| FB reservas | A3 closed via 3011 design; agenda Master still open | Keep **Necessita decisão** until Master/owner stamps agenda closed; default code = FB-only is OK to retest |
| Search copy | 304 «directos gravados» vs A3 «Artigos gravados» | Prefer A3 clearer copy; document divergence; C3 checks live after republish |
| Mig apply | A2 DPD mig applied prod; A1 dispute/notif **not** applied | Blocker list must say both states explicitly |
| Hub stamp local | A2 saw fleahub folder drift 268; A3 live 304-C1 | Trust **live** probe for stamp; local deploy folder may lag |

---

## PR list (Mission 307)

| Agent | PR | Branch |
|-------|----|--------|
| A4 | https://github.com/mareantiga-ctrl/fleaber/pull/1 | `cursor/a4-crosscut-review-c303` |
| A1 | https://github.com/mareantiga-ctrl/fleaber/pull/2 | `cursor/a1-payments-307-c4c7` |
| A3 | https://github.com/mareantiga-ctrl/fleaber/pull/3 | `cursor/a3-hub-ux-307-clean-5fa5` |
| A2 | https://github.com/mareantiga-ctrl/fleaber/pull/4 | `cursor/a2-reservations-logistics-ec44` |

---

## Bottom line (second-pass)

307 **advanced** several items that 304 left open (resume, return→Mensagens, DPD phases, botões, FB filter attempt, saco dual-count, App ⋮, CP, cancel-notif/dispute migrations).  
It did **not** finish commercial integrity: **NO-GO**, **no independent PASS**, apply/publish/redeploy blockers, tree-split risk, guest E2E missing, #60 still deferred, matrix untouched.
