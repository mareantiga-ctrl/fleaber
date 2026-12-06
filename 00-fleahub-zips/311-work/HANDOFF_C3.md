> **A2 F-006 PASS reseal 2026-12-06:** tip settle **DEFERRED**; F-005 **PASS**; F-006 **PASS** (natural cron); lives **0**. Missão **não encerrada**.
# HANDOFF → C3 — Missão 311 (continuity checkpoint)

**From:** A2/A4 · **Date:** 2026-12-06 Europe/Lisbon · ~08:44 UTC  
**Status:** **Continuity GO** · F-006 closed · missão **NÃO ENCERRADA** · **≠ C3 PASS** · **NO-GO**  
**Runtime:** APK **3111** · Hub **311-C1**  
**Rule:** auto-reseal ZIP+SHA before any pause

Matriz: `docs/c1-311-matriz-implementacao.md` · A2: `internal/a2-311-f006-reprobe-pass.md`

---

## A2 continuity landing (this checkpoint)

| ID | Estado | Nota |
|---|---|---|
| **F-309-005** | **PASS** | Order `65a3bde8` **enviado** (device) |
| **F-309-001 tip** | **DEFERRED** | settle deferred — do not ask owner |
| **F-309-006** | **PASS** | Natural cron job17 @ 19:15 UTC 2026-12-04 · sample `d896fe22…` **concluido** · cohort 18/19 · dry `{concluded:0}` · **no backdate** |
| Stock 003/004 | Autonomous PASS | Device still A3 |
| RT-297 while-open | **FIX REQUIRED** (A3) | unchanged |

## A3 next (from A2 prep)

1. Tip: complete Stripe **TEST** pay on pending / new tip → wallet  
2. 005: seller chat order `357d7e2d-…` → «Marcar como enviado» → expect `enviado` (not `not_hand_delivery`)  
3. RT-297 while-open fix  
4. Stock device · cross-publish  

## Hard flags

NO-GO · LIVE OFF · DPD comercial OFF · FIXED≠PASS · no backdate · HOLD-12845/48FBE · no secrets

## Checklist

- [x] Continuity GO  
- [x] A2: 005 PASS · tip deferred · **006 PASS** (natural cron)  
- [x] Checkpoint ZIP reseal (F-006 PASS)  
- [ ] A3 landings on tip settle / 297 / stock  
- [ ] Final A4 crosscut + C1  

