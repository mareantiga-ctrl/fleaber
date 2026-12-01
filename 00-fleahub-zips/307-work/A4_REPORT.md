# A4 Report — Mission 307 (Independent cross-cutting review)

**Agent:** A4 · Commander C1 · Fleaber Mission 307  
**Machine:** Windows DESKTOP-7V43EAE  
**Repo confirmed:** `C:\Users\Casa\Desktop\Fleaber\fleaber`  
**Drafted:** 2026-12-01 ~18:35 Europe/Lisbon  
**Method:** Original sources **before** sibling A1/A2/A3 conclusion reports.  
**Verdict:** **NO-GO** · **No fake PASS** · Denominators **not** shrunk.

---

## 0. Environment + ZIP index

See `ZIP_INDEX_307_A4.md` (SHA256 for 303/304/305/306).

| Check | Result |
|-------|--------|
| Repo path | Confirmed |
| Required ZIPs 303–306 | Present under `00-fleahub-zips/` |
| A4 extract | `00-fleahub-zips/307-work/a4-extract/303` + `306` |
| Shared 304 unpack | `00-fleahub-zips/307-work/extract-304` |
| Continuity seed | `00-fleahub-zips/307-work/continuity/` (+ worktree `fleaber-a4-307` branch `cursor/a4-crosscut-review-c303`) |
| Sibling conclusion reports at draft time | **Absent** (`A1_REPORT`/`A2_REPORT`/`A3_REPORT` not present) → second-pass N/A yet |
| Device TCL | Not claimed by A4 (exclusive rule respected) |

### Baseline contradictions (do not paper over)

1. **Hub stamp file** `deploy/fleaber_pt/version.json` = `304-C1` / build `3040`.  
2. **APK prova** SHA `CAAD8B15…D4E6` versionCode **3040** present.  
3. **`pubspec.yaml` still `1.0.0+3020`** in this checkout → source versionCode ≠ claimed APK. Treat APK/Hub as *claimed artefacts*, not as proven-on-device by A4.  
4. Main checkout was dirty and later on A2 branch `cursor/a2-reservations-logistics-ec44`; A4 uses dedicated worktree for commits.

Policy flags from sources: Stripe **TEST**, DPD comercial **OFF**, ship_by **OFF**, domain `.pt` commercial reference, **NO-GO**.

---

## 1. Independent draft — what 304 actually closed vs claimed

Primary obligation sources: `HANDOFF_C1_AUDITORIA_303.md` (20 repair slots), `RELATORIO_DONO_304.md`, `PROVAS_P0.md`, migrations/code in ZIP 304 + current tree.

**Full table:** `304_RECONCILIATION.csv` (every HANDOFF slot + meta).

### Scoreboard (A4 classification — not C3 PASS)

| Bucket | Count (obligation rows) | Meaning |
|--------|-------------------------|---------|
| Corrigido aguarda reteste C3 | 11 | Code/migration evidence in 304/tree; **no** independent runtime PASS |
| FAIL / still open | 7 | Explicitly not delivered or contradicted |
| Parcial | 4 | Partial code or surface-incomplete |
| Necessita decisão / Adiado / Intencional / Não testado | 4 | Master/owner/policy/fresh guest |

**Claimed delivered (tech evidence only):** guest anon GRANT; conjuntos claim lines; hand preview allowlist; cancel unpaid RPC; Stripe abandon cleanup; phone modal; `entregue`→«Entregue»; Avaliar CTA; Marcar como enviado; Hub desktop Bloquear/Denunciar; search «directos gravados».

**Still FAIL / open after 304 (cannot call complete):** DPD intermediate phases; botões largos agenda; FB reservas architecture; Stripe return Home vs Mensagens; cancel notif freshness; CP autofill Hub; resume-expired + orphan CS (302 claimed, **303 re-FAILED**, **304 did not claim close**); tips/rifas **#60 ADIADO**.

**Parcial / contradictions inside delivery narrative:** proposta `forceNew` present but RELATORIO still lists chat antigo open; saco «neste live» fixed in live player copy but 303 re-FAIL on GRAVADO / Hub sheet lacks dual-count; App ⋮ still `FAIL_OWNER_APP` on lista while 304 text emphasizes Hub desktop.

---

## 2. Findings reconciliation (303 + inherited)

**Full table:** `FINDINGS_RECONCILIATION.csv`.

Sources read (not sibling 307 conclusions): all **19** files under `FINDINGS/`; `C1_TAREFAS_RESIDUAIS_HERDADAS.md`; `LISTA_TRABALHO_3011.csv` (119 rows); `PAINEL_COBERTURA.md` (303); `LISTA_DEFEITOS_RECONCILIADOS_302.md`; ACEITACAO A1–A4 FASE1; `RETESTES_OBRIGATORIOS_C3.md`; `INTERVENCOES_PROPRIETARIO.md`; agendas FB/botões; matrix `docs/cobertura-fleaber/data/MATRIZ_MESTRA_FLEABER.csv` + `PAINEL_SUMMARY.json`.

### Matrix denominators — PRESERVE

From `MATRIZ_MESTRA_FLEABER.csv` / `PAINEL_SUMMARY.json` (mission stamp **299** on summary file — still the on-disk master counts):

| Counter | Value |
|---------|------:|
| Total verificações | **927** |
| PASS_ATUAL | **570** |
| PASS_VALIDO | **240** |
| PASS_PROVISORIO | **4** |
| FAIL_ATUAL | **51** |
| PARTIAL | **45** |
| BLOCKED | **16** |
| ADIADO | **1** |

A4 **forbids** shrinking these denominators or converting PARTIAL/BLOCKED into PASS by omission. C3 consolidates; A4 does not rewrite matrix data files.

### Lista 301.1 / 303 placar — contradictions explained (not “fixed” by A4)

| Claim in 303 PAINEL | Measured in `LISTA_TRABALHO_3011.csv` | Explanation |
|---------------------|----------------------------------------|-------------|
| Lista **117** | **119** rows | Two 303 findings rows added (`F-A1-303-HAND-CHAT-PREVIEW`, `F-A3-303-HUB-PRODUCT-NOT-FOUND-ANON`, etc.) — placar text lagged CSV growth |
| POR_TESTAR humano **38** | estado_3011 `POR_TESTAR` = **69** | Painel counted a *human session subset*; CSV still holds broader POR_TESTAR including untouched technical/human backlog. **Do not delete 31 rows** to match placar |
| FAIL abertos ~**17** | estado_303 containing FAIL = **13**; estado_3011 FAIL_CONFIRMADO = **25**; FINDINGS md = **19** | Triple ledger: CSV `estado_303` sparsely filled (95 empty); many owner FAILs live in FINDINGS/INTERVENCOES/PAINEL narrative without CSV write-back. Apparent “17” is a session rollup, **not** a license to drop FINDINGS |
| A4 FASE1 **0/17** retests 302 validated | Still true at 303 close | 302 `CORRIGIDO_TECNICO` ≠ independent PASS; several 302 “closes” **re-FAILED** in 303 (resume, orphan, FB, denunciar App, saco count, hand preview) |

### High-severity inherited contradictions (302 vs 303)

1. **Resume expired / orphan CS:** 302 listed CORRIGIDO_TECNICO; 303 ACEITACAO_A2 + lista `FAIL_CONFIRMADO_303`; 304 RELATORIO **does not** claim fix → treat as **open FAIL**.  
2. **Saco neste live:** 302 CORRIGIDO on player; 303 owner #31–32 FAIL again → surface incomplete.  
3. **Denunciar:** 302 CORRIGIDO menus; 303 App ⋮ FAIL_OWNER_APP; 304 delivers Hub desktop explicitly → App retest mandatory on APK 3040.  
4. **Guest settle:** recovery PASS for historic charge ≠ fresh guest E2E (RETESTES P0 #1 still due).  
5. **Hand:** GUC money isolated PASS; seller path FAIL on preview → 304 allowlist is necessary but **unproven** until C3.

---

## 3. Cross-cutting risks / omissions for Commander

1. **Fake-completeness risk:** RELATORIO_DONO_304 reads as P0 applied + owner retest list, while intermediate DPD, FB, resume/orphan, notifs, CP, return-nav remain open — pack is **repair delivery**, not audit close.  
2. **Security BATATA:** cancel path must keep money immutability (RPC, not client nulling CS). A4 saw RPC wiring — good direction; still needs hostile retest.  
3. **No mass financial force** on 18 inconsistent paid hand orders / wallet €37.50 legacy.  
4. **Manual resume #60 tips/rifas** must stay on AUDIT_HANDOFF (explicitly deferred).  
5. **Worktree hygiene:** multiple agents on one machine; A4 branch `cursor/a4-crosscut-review-c303`. Shared CSV paths announced in `A4_SHARED_EDIT_ANNOUNCE.txt`.

---

## 4. Second-pass vs A1–A3 (status)

**Independent draft complete first.**  
At write time, `A1_REPORT.md` / `A2_REPORT.md` / `A3_REPORT.md` were **not** present under `307-work/`.  

→ **Second-pass omission check: deferred.** When sibling reports land, A4 will label a clearly marked addendum `A4_REPORT_SECOND_PASS.md` (or section) without rewriting this independent baseline.

---

## 5. Deliverables written by A4

| Path | Role |
|------|------|
| `00-fleahub-zips/307-work/A4_REPORT.md` | This report |
| `00-fleahub-zips/307-work/304_RECONCILIATION.csv` | Every 304 obligation |
| `00-fleahub-zips/307-work/FINDINGS_RECONCILIATION.csv` | 303 + inherited findings |
| `00-fleahub-zips/307-work/ZIP_INDEX_307_A4.md` | ZIP SHA index |
| `00-fleahub-zips/307-work/AUDIT_HANDOFF.md` | Seed for other-Cursor C3 |
| `00-fleahub-zips/307-work/continuity/*.md` | Continuity pack (no secrets) |

---

## 6. Bottom line for C1

- **304 is not integrally complete** against its own 303 handoff obligation list.  
- Several P0/P1 items have **credible technical patches** awaiting **independent C3 / owner** cycles.  
- Several P1 items are **unfixed** or **regressed relative to 302 claims**.  
- Matrix **927 / FAIL 51 / PARTIAL 45 / BLOCKED 16** stands.  
- **NO-GO** remains. Tips/rifas **#60** queued for resume.
