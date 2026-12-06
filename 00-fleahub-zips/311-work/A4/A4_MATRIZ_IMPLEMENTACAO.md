# C1 — Matriz de implementação Missão 311

**Maintainer:** A4 · **Atualizado:** 2026-12-06 Europe/Lisbon · A3 gaps **cleared** (REG+stock+AD-311-03)  
**Master tip:** `3ca1a46` (#36) · stack `#27–#36`  
**Runtime:** APK **3111** · Hub **311-C1**  
**Missão:** **NÃO ENCERRADA** · continuity **GO** · A3 remaining gaps **PASS** · awaits **C1 revisão** / C3  
**Política:** NO-GO comercial · C3 matriz **927 intacta** · **FIXED_IN_PROD ≠ C3 PASS** · Stripe TEST · DPD OFF · **no backdate**  
**Permanent rule:** **auto-reseal ZIP + `.sha256` before any pause**

### Pack (this checkpoint seal)

| Campo | Valor |
|---|---|
| ZIP | `00-fleahub-zips/311-C1-UNIFICACAO-COMERCIAL-APP-HUB-E-CORRECOES-309.zip` |
|| SHA-256 | `AD46F95C2777B8495ED87BE4B2A12215F00F9E4C8A48FC24FACCA559994BCCCE` |
| Sidecar | `.zip.sha256` |

---

## Continuity open work (active queue)

| Track | Owner | Estado | Acção |
|---|---|---|---|
| **F-309-001 tip** | A3→A4 | **PASS** · ≠ C3 PASS | #36 · tip `b7bfbd77` · wallet **14.72** |
| **RT-F-A4-297-001 while-open** | A3→A4 | **PASS** · ≠ C3 PASS | #32 · LRR `5ac472b3` · «Reserva recusada» ~18s |
| **F-A4-301-003/004 stock device** | A3→A4 | **PASS** · ≠ C3 PASS | Live Catálogo Disp qty↔BD · live `2fe4a32b` ended · aviso empty **cleared** |
| **F-309-005 carrier mark** | A3 | **PASS** · ≠ C3 PASS | Order `65a3bde8` enviado |
| **F-309-006 gesto** | A2→A4 | **PASS** · ≠ C3 PASS | #35 · natural cron · `d896fe22…` |
| **REG-311 / cross-publish** | A3→A4 | **PASS** · ≠ C3 PASS | tips+reservas+pay+publish evidence pack |
| **AD-311-03 no-handle** | A3 | **N/A** | PROD 0 sellers without handle · code path MERGED |
| Final A4 + C1 | A4→C1 | **READY for C1 review** | all A3 gaps closed |

---

## Device closed (pass 1+2 + A3 clear)

| ID | Estado |
|---|---|
| Bake/install/Hub · 002/003 · AD-311-04 · 004 guest · no-showcase · App↔Hub parity | **PASS** |
| AD-311 no-handle | **N/A** (reconfirmed 2026-12-06) |
| RT-297 re-enter + while-open | **PASS** (3111 device 2026-12-06) |
| Tip / 005 / 006 / stock / REG | **PASS** |

---

## Matriz

| ID | Finding C3 or arch decision | Cause | Subagent | Fix | Files | Migration | Tests | Evidence | State | C3 retest needed |
|---|---|---|---|---|---|---|---|---|---|---|
| AD-311-01 | App+Hub plataforma | Decisão 311 | A1 | Catálogo unificado | #27 | `…193000` PROD | App↔Hub **PASS** | a3 E2E | **PASS** + MERGED | sim |
| AD-311-02 | hub_published ≠ gate | Showcase | A1+A2 | Ungate + assert | #27+#28 | PROD | no-showcase **PASS** | a3 E2E | **PASS** + MERGED | sim |
| AD-311-03 | Handle ausente OK | Hard-fail | A1+A3 | slug; isShowcase | #27+#29 | A1 | **N/A** | A3_311_AD31103_NO_HANDLE | MERGED; **N/A** | não |
| AD-311-04 | Rifas sunset | Owner | A2+A3 | Soft-deny + UI | #28+#29 | A2 | CTA off **PASS** | a3 E2E | **PASS** + MERGED | parcial |
| F-309-001 | Tip HTTP 400 / gray settle | JWT grant + source_check | A2→A3 | Edge + tip settle + `edge_stripe_api` | #28+#36 | `…200000` | settle **PASS** · wallet **14.72** | tip-settle · tip `b7bfbd77` | **PASS** + MERGED `#36` · **≠ C3 PASS** | **sim** |
| F-309-002 | Buyer AO VIVO | Stale liveRow | A3 | Realtime+poll | #29 | não | **PASS** | a3 E2E | **PASS** + MERGED | sim |
| F-309-003 | Seller GRAVADO | openArena | A3 | →Home | #29 | não | **PASS** | a3 E2E | **PASS** + MERGED | sim |
| F-309-004 | Guest ficha | List≠PDP | A1 | hub_products | #27 | A1 | **PASS** | guest PDP | **PASS** + MERGED | sim |
| F-309-005 | Mark enviado DPD→mão | Chat→hand RPC | A2+A3 | carrier RPC | #30+#34 | `…090000` | device **PASS** | a3 F005 | FIXED_IN_PROD; device **PASS** (`65a3bde8`) · **≠ C3 PASS** | **sim** |
| F-309-006 | Cron conclude | updated_at | A2 | Schema align | #30+#35 | `…091000` | natural cron **PASS** | a2-311-f006-reprobe-pass · PR #35 | **PASS** · sample `d896fe22…` · **≠ C3 PASS** | **sim** |
| F-A4-301-003 | Stock titular | holds | A2+A3 | `v_own_hold` | #30 | — | A2 PASS · live Catálogo Disp **PASS** | A3_311_STOCK_003_004_DEVICE · live `2fe4a32b` | **PASS** · **≠ C3 PASS** | **sim** |
| F-A4-301-004 | Stock terceiro @0 | concorrência | A2+A3 | Fail-closed | #30 | — | A2 PASS · live Catálogo Disp **PASS** | idem | **PASS** · **≠ C3 PASS** | **sim** |
| RT-F-A4-297-001 | Chat stale pós-reject | while-open | A3 | LRR poll 8s | #31+#32 | — | device **PASS** while-open | A3_311_RT297 · LRR `5ac472b3` | **PASS** + MERGED · **≠ C3 PASS** | **sim** |
| F-309-007 | Rifa full_name | get_state | A2 | strip PII | #28 | A2 | histórico | — | MERGED | parcial |
| HOLD-* | holds | política | — | intactos | — | — | — | — | HOLD | não |
| REG-311-* / cross-publish | regressões | — | A3 | tips/reservas/pay/publish | — | — | **PASS** | A3_311_REG_CROSS_PUBLISH | **PASS** · **≠ C3 PASS** | **sim** |

**PR #30:** MERGED · `8f06f04` · **#31** `dd3823b` · **#32** while-open `ddc90b8` · **#34** F-005 · **#35** F-006 PASS `cf02f1b` · **#36** tip settle `3ca1a46`

---

## Placar C3 (só leitura)

927 · 810+4 · 51/45/16/1 · **0** fechadas por 311

## Bake / runtime

| Surface | Build |
|---|---|
| APK | **3111** · `4CDD7147D46DEB715ACE14FCFB8DB4B6E5CEF4E4B3D3AB04B021F780F11DD350` |
| Hub | **311-C1** |
| Supabase | PROD `bpmpkzwnrbmuqnhgdscf` · Stripe TEST · DPD OFF |

## Ops rule (permanent)

Before **any** pause / handoff idle: A4 **auto-reseals** `311-C1-UNIFICACAO-COMERCIAL-APP-HUB-E-CORRECOES-309.zip` + `.sha256` and refreshes VERSION_MANIFEST / matriz / HANDOFF / fleahub-zips README. No waiting for explicit reseal asks.

## Changelog

| Quando | O quê |
|---|---|
| **2026-12-06 A3 gaps clear** | REG-311 **PASS** (tips/reservas/pay/publish) · stock live Catálogo Disp qty↔BD **PASS** (live `2fe4a32b`, aviso cleared) · AD-311-03 **N/A** reconfirm 0 no-handle · lives **0** · ZIP reseal |
| **2026-12-06 A3 queue clear → A4** | RT-297 **PASS** · stock was PASS COM AVISO (superseded) · tip+006 PASS |
| **2026-12-06 F-309-001 PASS** | #36 MERGED `3ca1a46` · tip `b7bfbd77` · wallet 14.15→14.72 · Edge `edge_stripe_api` |
| **2026-12-06 F-309-006 PASS** | CredMan · `d896fe22…` concluido · job17 19:15 UTC Dec 4 · PR #35 |
| **A3 F-005 PASS reseal** | Order `65a3bde8` enviado · APK 3111 |

