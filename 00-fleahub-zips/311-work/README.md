# 311-C1 — Unificação comercial App/Hub + correcções auditoria 309

**Pack:** `311-C1-UNIFICACAO-COMERCIAL-APP-HUB-E-CORRECOES-309.zip`  
**Master tip:** `3ca1a46` (merge #36 tip settle) · prior F-005 `7efb74e` (#34)  
**Embalado:** 2026-12-06 Europe/Lisbon · **A3 F-309-001 PASS reseal**  
**Missão:** **NÃO ENCERRADA** · **≠ C3 PASS** · **NO-GO**

## Estado explícito (ler primeiro)

| Item | Estado |
|---|---|
| F-309-001 tip | **PASS** — in-app Gorjeta→Pagar · tip `b7bfbd77` completed · wallet 14.15→14.72 · PR **#36** MERGED · Edge `edge_stripe_api` |
| F-005 visibility PR #34 | `7efb74e` · order `65a3bde8` **enviado** |
| F-309-006 gesto | **PASS** — natural cron job17 @ 19:15 UTC 2026-12-04 · sample `d896fe22…` concluido |
| Bake APK / Hub | APK **3111** · Hub **311-C1** |
| Install | TCL + Redmi **3111** |
| Lives | **0** active |
| RT-297 while-open | code `ddc90b8` MERGED · device **RETEST** (chat-only, no Mux) |
| Stock 003/004 device | A2 PASS · device **PARTIAL/OPEN** |
| GO comercial / PASS C3 | **NO-GO** · **≠ C3 PASS** |

## Conteúdo

| Path | O quê |
|---|---|
| `README.md` / `LEIA-ME.txt` | Este índice |
| `VERSION_MANIFEST.md` | Tip + APK + Hub |
| `A2/` | Report, continuity, provas |
| `A3/` | Bake + F-005 PASS provas |
| `A4/` | Matriz implementação |
| `MIGRATIONS/` | SQL 311 |
| `EDGES/` | Tip Edge source (**sem secrets**) |
| `a3-evidence/` | APK 3111 · tip settle proofs · F-005 dumps |

**Sem passwords, service_role keys, CredMan ou stream keys neste pack.**
