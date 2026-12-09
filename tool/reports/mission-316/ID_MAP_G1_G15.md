# Mission 316 — ID map G1–G15 (bake tip 7f9d43a / E02)

**FIXED ≠ C3 PASS · NO-GO comercial · Stripe TEST · DPD OFF**

| Group | Status in bake tip | PR | Notes |
|---|---|---|---|
| G1 Hub video letterbox | FIXED_CODE | #64 | LM-01592 · AC-0044/63 |
| G2 Bag preview stale | FIXED_CODE | #64 | LM-01593 · AC-0046/47/63 |
| G3 Hub tip UX | FIXED_CODE | #64 | LM-01594 · AC-0048 |
| G4 Hub settings spinner | FIXED_CODE | #64 | LM-01597 · AC-0008 |
| G5 Bundle discount SELECT | FIXED_CODE + PROD mig | #65 | LM-00951/745 · AC-0067–69 |
| G6 Offer ship pickup UX | FIXED_CODE | #65 | LM-01598 · AC-0070 |
| G7 Checkout offer money-seal | FIXED_CODE + CPI | #65 | LM-00853 · AC-0078 |
| G8 Pay-after-accept stock | FIXED_CODE + mig | #65 | LM-00709/943/944 · AC-0079/83 |
| G9 Stripe App return | FIXED_CODE + CPI | #63 | LM-00734/752/753/945/1582 · AC-0080 |
| G10 Cancel card raw token | FIXED_CODE | #63 | LM-01599 · AC-0086 |
| G11 Cancel chat bump | FIXED_CODE + PROD mig | #63 | LM-01600 · AC-0086 |
| **G12 Guest Hub login wall** | **OWNER_DECISION KEEP_AUTH_WALL** | — | LM-00666/857 · AC-0089 · Owner 2026-12-09: registo obrigatório; compra visitante adiada pós-lançamento |
| G13 Hand chat label CTA | FIXED_CODE | #63 | LM-00730/888/897/957 · AC-0094 |
| G14 DPD weight band UI | FIXED_CODE | #63 | LM-00033/1019/1151/1165/1581 · AC-0097 |
| G15 Seller review guard | FIXED_CODE + PROD mig | #65 | LM-01601 · AC-0105 |

## Owner decision / closed without code (explicit)

- **G12 OWNER_DECISION KEEP_AUTH_WALL** — Guest Hub buy → login wall. Owner 2026-12-09: keep registration required to buy; visitor purchase deferred post-launch (not a launch fix). Backend guest path remains unused by design until post-launch. See `mission-316-hub-slice-report.md` + E02 brief.
