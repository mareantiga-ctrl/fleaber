# 245-D10 — Ultra Red Team Cego Total — Resumo Executivo

**Missão:** auditoria independente, cega, transversal (STOP para corrigir).  
**Data:** 2026-11-12  
**Alvo:** código local + PROD `bpmpkzwnrbmuqnhgdscf` (SQL RO via CredMan) + HTTP público + Edge anónimo.  
**Baseline confirmada:**
- App/código: `pubspec` **1.0.0+2048**
- FleaHub público: `version.json` build **2048**, stamp **244.2-hub-publish-20261112**
- Artefacto APK 2048 no workspace: **não encontrado** (instalação no device **não verificada** nesta sessão)
- Lives activas PROD: **0**
- Stripe LIVE / DPD comercial: **não activados** por esta missão

## Veredito

### **NO-GO**

Dois achados **P1 CONFIRMADOS** em produção afectam integridade comercial (stock) e o fluxo de provas/disputas (allowlist de storage apontada a staging). Não há GO para Stripe LIVE, DPD comercial nem lançamento público sem correcção e reteste.

## Achados principais (fase cega)

| ID | Sev | Estado | Título |
|----|-----|--------|--------|
| D10-245-F001 | P1 | CONFIRMADO | Allowlist de URLs de storage em PROD só aceita host **staging** |
| D10-245-F004 | P1 | CONFIRMADO | Holds zombi `status=active` + `released_at` preenchido → overhold em `batata_product_held_qty` na TTL |
| D10-245-F002 | P2 | CONFIRMADO | `/fleahub/hub.html` e `/fleahub/stripe-success/` = **404** (raiz OK; SPA hash OK) |
| D10-245-F003 | P2 | CONFIRMADO | `main.dart.js` do Hub PROD embute URL+anon JWT de **staging** além de PROD |
| D10-245-F005 | P2 | CONFIRMADO | Flags BD `dpd_*_rates/home` `enabled=true` com notas «OFF»; Edge usa `Deno.env` → dualismo |
| D10-245-F006 | P2 | CONFIRMADO | Sessão `ops_env` activa há **6+ dias** (test/qa) |
| D10-245-F007 | P2 | CONFIRMADO | Fila expire com 37 linhas processadas/tombstone sem limpeza |
| D10-245-F008 | P2 | CONFIRMADO | Encomendas `pago` sem IDs Stripe / `amount_paid_cents` null |
| D10-245-F009 | P2 | CONFIRMADO | `live_reservation_requests` pending desde Set–Out/2026 |
| D10-245-F010 | P2 | CONFIRMADO | `dpd-expedition` aceita `body.weight_kg` se peso da order for null (create gated) |
| D10-245-F011–F014 | P3 | CONFIRMADO | Higiene grants/pairing/iban columns/raffle anon grant |

## O que **não** falhou (amostra)

- Guards financeiros em `orders` (money/paid status) presentes — UPDATE directo a `pago` pelo JWT **não** é trivial.
- `user_type` admin imutável via JWT (trigger).
- Stream keys Mux: SELECT revogado a anon/authenticated.
- REST anon a `orders`/`wallets`/`profiles(iban)` → `[]` (RLS efectivo).
- Edge money/DPD sensíveis → 401/403 sem auth.
- `auth-recover` com allowlist de `redirect_to`.

## Saturação

Paragem justificada após 15 rondas PROD RO + probes HTTP/Edge/código: superfícies críticas cobertas; hipóteses P0/P1 maiores verificadas ou bloqueadas; últimas rondas só refinaram a classe «holds zombi» sem nova classe P0. Ver `08_SATURACAO.md`.

## Comparação histórica (pós-cego)

Ver `07_COMPARACAO_HISTORICA.md`. Destaque: **F004** classificada **NOVA**; **F001** alinhada a evidência antiga de allowlist staging (ainda presente pós-244) → **JÁ CONHECIDA / NÃO FECHADA**.

## Limites

Sem mutações PROD, sem Stripe LIVE, sem DPD comercial, sem APK no device, MCP sem projecto PROD (CredMan RO). Sem PII/secrets no ZIP.
