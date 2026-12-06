# A3 — REG-311 / cross-publish App↔Hub

**When:** 2026-12-06 ~09:53 Europe/Lisbon  
**APK 3111** · Hub **311-C1** · NO-GO · Stripe TEST · lives **0**  
**Verdict:** **PASS** (≠ C3 PASS)

Machine JSON: `a3-evidence/A3_311_REG_CROSS_PUBLISH.json`

## Tracks

### Tips — PASS
- Tip `b7bfbd77` **completed** · amount 1.00 · seller_amount 0.57 · wallet **14.72**
- Evidence: tip settle JSON + buyer/seller shots · PR #36 `edge_stripe_api`

### Reservas — PASS
- LRR `5ac472b3` reject while chat open → UI «Reserva recusada» (~18s)
- Evidence: `A3_311_RT297_WHILE_OPEN.json` + while-open shots

### Pay — PASS
- Order `65a3bde8` status **enviado** · price_total **3.28** · amount_paid_cents **328** · channel c2c
- Evidence: F-309-005 device mark + f005 shots

### Publish App↔Hub — PASS
- Product QA2953 `7c2865ed…` · App qty 3 / price 2.50 · **on Hub** handle `qa2971s242873`
- Drafts correctly **not** on Hub
- Evidence: guest Hub profile shots · App marketplace · guest API parity · hub version.json 200

## Policy note
Device/API PASS for mission continuity only. Independent C3 retest still required.
