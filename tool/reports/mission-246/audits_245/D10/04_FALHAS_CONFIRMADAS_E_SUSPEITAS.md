# Falhas — confirmadas e suspeitas (fase cega)

Legenda de estado: **CONFIRMADO** | **SUSPEITO** | **NÃO TESTADO** | **MITIGADO** (hipótese rejeitada).

---

## D10-245-F001 — Allowlist de storage só aceita staging (PROD)

- **Severidade:** P1  
- **Estado:** CONFIRMADO  
- **Componente:** Postgres PROD — `batata_dispute_proof_url_ok`, guards de dispute replies/label, chat image/json card, `batata_orders_guard_proof_url`  
- **Condições:** Utilizador em PROD faz upload para storage PROD (`bpmpkzwnrbmuqnhgdscf`) e tenta anexar prova/imagem  
- **Esperado:** Host PROD (e/ou allowlist multi-project) aceite  
- **Observado:** Funções só permitem `https://fxdknzrqjenzqcvnwqqq.supabase.co/storage/%` — **sem** host PROD  
- **Evidência:** `PROVAS/prod_ro_probe_r3.json` (`dispute_host_lines`); `prod_ro_probe_r8.json` (`staging_only_fns`, count=6)  
- **Impacto:** Disputas/provas/chat media em PROD falham ou forçam URLs de staging (confusão de ambiente / UX bloqueada / risco de dados no sítio errado)  
- **Causa provável:** Migrations SEC históricas hardcoded a staging nunca actualizadas para PROD  
- **Recomendação:** Allowlist paramétrica (ambos os refs ou config) + teste de upload PROD  
- **Confiança:** Alta  

---

## D10-245-F004 — Holds zombi `active`+`released_at` overcontam stock na TTL

- **Severidade:** P1  
- **Estado:** CONFIRMADO  
- **Componente:** `commerce_checkout_holds` + `batata_product_held_qty`  
- **Condições:** Hold com `status='active'`, `released_at` NOT NULL, `expires_at > now()`, `covers_guaranteed=false`  
- **Esperado:** Após release, `status='released'` (ou held_qty ignora `released_at IS NOT NULL`)  
- **Observado:** 7 zombies `active`+`released_at`; **1** ainda dentro da TTL no momento do probe; `batata_product_held_qty` soma `status='active' AND expires_at>now()` **sem** filtrar `released_at`  
- **Evidência:** `PROVAS/prod_ro_probe_r12.json`, `r15.json`, `held_qty_full.sql.txt`, `prod_ro_probe_r14.json`  
- **Impacto:** Escassez artificial de stock / checkout negado durante a janela TTL residual  
- **Causa provável:** Caminho de release incompleto ou corrida (funções canónicas vistas setam ambos os campos; estado inconsistente persiste)  
- **Recomendação:** (1) backfill `status='released'` onde `released_at` set; (2) held_qty: `AND released_at IS NULL`; (3) constraint/CHECK  
- **Confiança:** Alta (impacto); média-alta (causa exacta do writer)  

---

## D10-245-F002 — Paths Hub sob `/fleahub/` 404 vs publish 244.2

- **Severidade:** P2  
- **Estado:** CONFIRMADO  
- **Componente:** FleaHub nginx/FTP  
- **Condições:** GET `https://fleaber.pt/fleahub/hub.html`, `.../stripe-success/`  
- **Esperado:** 200 (conforme `PUBLISH_244_2.md`)  
- **Observado:** 404; raiz `/hub.html` e `/stripe-success/` 200; SPA `/fleahub/#/stripe-success` carrega shell  
- **Evidência:** probes HTTP R1; `PROVAS/baseline.txt`  
- **Impacto:** Deep links/bookmarks/OAuth auxiliares que usem paths físicos sob `/fleahub/` falham; fluxo Stripe hash parece OK  
- **Recomendação:** Publicar ficheiros nos paths documentados **ou** corrigir documentação + redirects  
- **Confiança:** Alta  

---

## D10-245-F003 — Bundle Hub PROD contém credenciais staging

- **Severidade:** P2  
- **Estado:** CONFIRMADO  
- **Componente:** `https://fleaber.pt/fleahub/main.dart.js`  
- **Condições:** Qualquer cliente descarrega o JS  
- **Esperado:** Release production só com URL/anon PROD (staging ref apenas em checks de recusa)  
- **Observado:** Host staging + JWT anon staging embutidos juntamente com PROD  
- **Evidência:** extract sanitizado no diário; hosts confirmados  
- **Impacto:** Amplia superfície contra projecto staging; confusão de ambiente  
- **Recomendação:** Build web production sem tree-shake de fallback staging+key; tree-shake dart-defines  
- **Confiança:** Alta  

---

## D10-245-F005 — Dualismo flags DPD BD vs Edge env

- **Severidade:** P2  
- **Estado:** CONFIRMADO  
- **Componente:** `fleaber_feature_flags` + `create-payment-intent` (`DPD_SHIPPING_RATES_LIVE` / `DPD_HOME_CHARGES_ENABLED`)  
- **Observado:** BD `enabled=true` com `note` a dizer OFF até GO; Edge decide por env `=== "1"`  
- **Evidência:** `prod_ro_probe_r11.json`; `create-payment-intent/index.ts` L56–70  
- **Impacto:** Operadores podem crer tarifas OFF enquanto Edge cobra Célia (ou o inverso)  
- **Recomendação:** Fonte única de verdade + painel ops a reflectir env efectivo  
- **Confiança:** Alta  

---

## D10-245-F006 — Sessão ops_env activa órfã (6+ dias)

- **Severidade:** P2  
- **Estado:** CONFIRMADO  
- **Componente:** `ops_env_sessions`  
- **Observado:** Sessão `stripe_mode=test`, `dpd_mode=qa`, `is_active=true` desde 2026-11-06  
- **Nota:** Bind é admin explícito (não auto a todas as orders); 158 orders/14d já sticky test/qa  
- **Impacto:** Higiene ops; risco de bind acidental a modo QA  
- **Recomendação:** Auto-close TTL + alarme  
- **Confiança:** Alta  

---

## D10-245-F007 — Tombstones na expire queue

- **Severidade:** P2  
- **Estado:** CONFIRMADO  
- **Observado:** 35 `gc_terminal_no_stripe` + 2 `reconciled_order_already_pago` com `processed_at` set mas linhas retidas e `next_retry_at` passado  
- **Impacto:** Ruído operacional; métricas «fila due» falsas; possível confusão com P0 histórico de queue não drenada  
- **Recomendação:** DELETE/archive após processed; métricas só `processed_at IS NULL`  
- **Confiança:** Alta  

---

## D10-245-F008 — `pago` sem Stripe ids / amount null

- **Severidade:** P2  
- **Estado:** CONFIRMADO  
- **Observado:** 60d: 6 `pago` sem PI/CS; 5 com `amount_paid_cents` null (amostra inclui «Pagamento na App»)  
- **Impacto:** Relatórios financeiros / refunds / reconciliação ambíguos  
- **Recomendação:** Classificar métodos sem Stripe; exigir `amount_paid_cents` em `pago`  
- **Confiança:** Média-alta (pode incluir fluxos mão/legados intencionais)  

---

## D10-245-F009 — LRR pending antigos

- **Severidade:** P2  
- **Estado:** CONFIRMADO  
- **Observado:** 5 `live_reservation_requests` `pending` desde 2026-09/10  
- **Impacto:** Capacidade / held_qty / UX vendedor  
- **Recomendação:** Expirar pending stale no cron  
- **Confiança:** Alta  

---

## D10-245-F010 — Peso DPD trust no body

- **Severidade:** P2  
- **Estado:** CONFIRMADO (código); exploração comercial **NÃO TESTADA** (create gated)  
- **Observado:** `weightKg = order.shipping_weight_kg ?? body.weight_kg ?? 1`  
- **Impacto:** Se create comercial ON, actor autenticado pode influenciar peso/etiqueta  
- **Recomendação:** Ignorar body; só snapshot selado da order  
- **Confiança:** Alta (código)  

---

## D10-245-F011 — Pairing claim público + `supabase_url` no sucesso

- **Severidade:** P3  
- **Estado:** CONFIRMADO  
- **Notas:** Rate 12/h; códigos 6 ainda aceites; RPC claim service-only  
- **Recomendação:** Remover `supabase_url` da resposta; acelerar sunset 6 dígitos  

---

## D10-245-F012 — Grant EXECUTE anon em raffle bonus

- **Severidade:** P3  
- **Estado:** CONFIRMADO (mitigado por `auth.uid` + buyer check)  
- **Recomendação:** REVOKE anon  

---

## D10-245-F013 — APK 2048 não verificável no workspace

- **Severidade:** P3 / bloqueio de evidência  
- **Estado:** CONFIRMADO (ausência de artefacto); device **NÃO TESTADO**  
- **Nota:** Código+Hub = 2048  

---

## D10-245-F014 — Privilegios de coluna iban/phone a anon

- **Severidade:** P3  
- **Estado:** CONFIRMADO (mitigado por RLS → REST anon `[]`)  
- **Recomendação:** REVOKE column SELECT anon  

---

## SUSPEITOS / NÃO TESTADOS

| ID | Nota |
|----|------|
| D10-245-S001 | Caminho writer exacto dos holds zombi (só `released_at`) — SUSPEITO |
| D10-245-S002 | Attempt `payment_processing` durante a auditoria — pode ser QA concorrente |
| D10-245-N001 | Stripe LIVE / DPD comercial E2E — NÃO TESTADO (proibido) |
| D10-245-N002 | UI Android 2048 no TCL/Redmi — NÃO TESTADO |
| D10-245-N003 | Advisors Supabase PROD via MCP — BLOQUEADO |

---

## Hipóteses rejeitadas / mitigadas (amostra)

- Buyer UPDATE `orders.status→pago` sem Stripe: **MITIGADO** (`guard_paid_status` / `guard_money_cols`).
- Self-admin via `profiles.user_type`: **MITIGADO** (trigger).
- Stream key leak via REST: **MITIGADO** (column revoke).
- Wallet INSERT JWT directo: **MITIGADO** (RLS sem policy insert).
- Open redirect auth-recover: **MITIGADO** (allowlist).
