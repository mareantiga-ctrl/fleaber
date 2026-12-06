# C1 — Matriz de implementação Missão 311

**Maintainer:** A4 · **Atualizado:** 2026-12-06 Europe/Lisbon · F-309-006 **PASS** (natural cron)  
**Master tip:** (see VERSION_MANIFEST / latest tip) · prior seal `#27–#31` + F-005 CTA `#34`  
**Runtime:** APK **3111** · Hub **311-C1**  
**Missão:** **NÃO ENCERRADA** · continuity **GO** · F-006 closed · tip settle deferred · stand by remaining A3 → final A4+C1  
**Política:** NO-GO comercial · C3 matriz **927 intacta** · FIXED≠PASS · Stripe TEST · DPD OFF · **no backdate**  
**Permanent rule:** **auto-reseal ZIP + `.sha256` before any pause**

### Pack (this checkpoint seal)

| Campo | Valor |
|---|---|
| ZIP | `00-fleahub-zips/311-C1-UNIFICACAO-COMERCIAL-APP-HUB-E-CORRECOES-309.zip` |
| SHA-256 | see sibling `.zip.sha256` (authoritative) |
| Sidecar | `.zip.sha256` |

---

## Continuity open work (active queue)

| Track | Owner | Estado | Acção |
|---|---|---|---|
| **F-309-001 tip** | A3 | **DEFERRED** settle | do not ask owner; Stripe TEST settle when ready |
| **RT-F-A4-297-001 while-open** | **A3 FIX REQUIRED** | aviso → fix | Harden poll/realtime while chat open |
| **F-A4-301-003/004 stock device** | A3 | **PARTIAL**/OPEN | Device UI (A2 autonomous PASS) |
| **F-309-005 carrier mark** | A3 | **PASS** | Order `65a3bde8` **enviado** (device) |
| **F-309-006 gesto** | A2 | **PASS** | Natural cron 2026-12-04 19:15 UTC · sample `d896fe22…` **concluido** · evidence CredMan reprobe |
| **Cross-publish / pay REG** | A3 | **OPEN** | After tip landings |
| Final A4 + C1 | A4→C1 | **STANDBY** | After remaining A3 landings |

---

## Device closed (pass 1+2) — unchanged

| ID | Estado |
|---|---|
| Bake/install/Hub · 002/003 · AD-311-04 · 004 guest · no-showcase · App↔Hub parity | **PASS** |
| AD-311 no-handle | **N/A** |
| RT-297 re-enter half | **PASS**; while-open = **FIX REQUIRED** above |

---

## Matriz

| ID | Finding C3 or arch decision | Cause | Subagent | Fix | Files | Migration | Tests | Evidence | State | C3 retest needed |
|---|---|---|---|---|---|---|---|---|---|---|
| AD-311-01 | App+Hub plataforma | Decisão 311 | A1 | Catálogo unificado | #27 | `…193000` PROD | App↔Hub **PASS** | a3 E2E | **PASS** + MERGED | sim |
| AD-311-02 | hub_published ≠ gate | Showcase | A1+A2 | Ungate + assert | #27+#28 | PROD | no-showcase **PASS** | a3 E2E | **PASS** + MERGED | sim |
| AD-311-03 | Handle ausente OK | Hard-fail | A1+A3 | slug; isShowcase | #27+#29 | A1 | **N/A** | a3 E2E | MERGED; **N/A** | não |
| AD-311-04 | Rifas sunset | Owner | A2+A3 | Soft-deny + UI | #28+#29 | A2 | CTA off **PASS** | a3 E2E | **PASS** + MERGED | parcial |
| F-309-001 | Tip HTTP 400 | JWT grant | A2→A3 | Edge + tip settle | #28 | `…200000` | settle **DEFERRED** | tip-fix · a2-continuity-tip | FIXED_IN_PROD; settle **DEFERRED** | sim |
| F-309-002 | Buyer AO VIVO | Stale liveRow | A3 | Realtime+poll | #29 | não | **PASS** | a3 E2E | **PASS** + MERGED | sim |
| F-309-003 | Seller GRAVADO | openArena | A3 | →Home | #29 | não | **PASS** | a3 E2E | **PASS** + MERGED | sim |
| F-309-004 | Guest ficha | List≠PDP | A1 | hub_products | #27 | A1 | **PASS** | guest PDP | **PASS** + MERGED | sim |
| F-309-005 | Mark enviado DPD→mão | Chat→hand RPC | A2+A3 | carrier RPC | #30+#34 | `…090000` | device **PASS** | a3 F005 | FIXED_IN_PROD; device **PASS** (`65a3bde8`) | **sim** |
| F-309-006 | Cron conclude | updated_at | A2 | Schema align | #30 | `…091000` | natural cron **PASS** | a2-311-f006-reprobe-pass | **PASS** · sample `d896fe22…` concluido · job17 @ 19:15 UTC Dec 4 | sim |
| F-A4-301-003 | Stock titular | holds | A2+A3 | `v_own_hold` | #30 | — | device **OPEN**/PARTIAL | STOCK | FIXED_IN_PROD; device **OPEN** | **sim** |
| F-A4-301-004 | Stock terceiro @0 | concorrência | A2+A3 | Fail-closed | #30 | — | device **OPEN**/PARTIAL | idem | FIXED_IN_PROD; device **OPEN** | **sim** |
| RT-F-A4-297-001 | Chat stale pós-reject | while-open | **A3** | LRR poll/realtime **fix required** | #31 + follow-up | — | re-enter PASS; while-open FAIL | a3 E2E | MERGED; **FIX REQUIRED** while-open | **sim** |
| F-309-007 | Rifa full_name | get_state | A2 | strip PII | #28 | A2 | histórico | — | MERGED | parcial |
| HOLD-* | holds | política | — | intactos | — | — | — | — | HOLD | não |
| REG-311-* / cross-publish | regressões | — | A3 | tips/reservas/pay/publish | — | — | **OPEN** | a3 E2E | **OPEN** | sim |

**PR #30:** MERGED · `8f06f04` · **PR #31:** MERGED · `dd3823b` · **PR #34:** F-005 CTA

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
| **2026-12-06 F-309-006 PASS** | CredMan reprobe · sample `d896fe22…` **concluido** · natural job17 tick 19:15 UTC Dec 4 · cohort 18/19 concluido · dry cron `{concluded:0}` · note `internal/a2-311-f006-reprobe-pass.md` · ZIP reseal |
| **A3 F-005 PASS reseal** | Order `65a3bde8` enviado · APK 3111 · tip settle deferred |
| **F-309-006 reprobe blocked** | Timer fired · **BLOCKED_NO_PROD_SQL** (superseded) |
| **A2 continuity checkpoint** | 005 QA seed · tip pending · 006 natural ~10.7h |
