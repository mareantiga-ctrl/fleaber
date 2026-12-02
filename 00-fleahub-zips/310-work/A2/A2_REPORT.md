# A2 — Mission 310 — Stock / reservas / encomendas / logística / cron

**Papel:** A2 (FSA-17)  
**BD:** PRODUCTION `bpmpkzwnrbmuqnhgdscf` via CredMan `FleaberProdPostgres` + pooler (`postgres.bpmpkzwnrbmuqnhgdscf`). **Confirmado antes de qualquer write.** Sem fallback para Supabase de teste.  
**Branch:** `cursor/a2-310-stock-logistics-cron-16df`  
**Política:** NO-GO · Stripe TEST · DPD comercial OFF · sem soft-hold 300 · sem C3 · sem #60 · sem force de elegibilidade em encomendas existentes.

Provas: `00-fleahub-zips/310-work/A2/provas/` (+ espelho em `tool/reports/mission-310/A2/`).

---

## Veredictos

| Tema | Resultado |
|---|---|
| Gate PROD CredMan `bpmp…` | **PASS** — 364 encomendas `ops_dpd_mode=qa`, 0 `commercial` |
| Schema `orders`: sem `updated_at` / sem `delivered_at` | **PASS (confirmado)** — tem `shipped_at`, `created_at`, `dpd_delivered_at`, `dpd_phase` |
| Titular (`v_own_hold` / `v_own_hold_prod`) no guarda | **Presente em PROD** (sha `22be96ff…`) — leitura; não reexecutei checkout |
| Opacity (engine bypass + pending fora de `available`) | **Presente** em `batata_live_item_stock` |
| Pending 45 min = validade do pedido, não bloqueio de stock | **Presente** (`interval '45 minutes'` em `batata_reserve_with_policy`); soft-hold 300 **ausente** (0 fns com `pending_soft_hold`; 0 callers de `batata_live_item_open_pending_qty`) |
| Revalidação atómica no checkout | **Marcadores presentes** (`stock_race_lost`, `pg_advisory_xact_lock`, `FOR UPDATE`) em `batata_commerce_checkout_begin` |
| Hand delivery RPC `batata_seller_mark_hand_enviado` | **Presente** (`not_hand_delivery`) |
| DPD intermédios | **Em `dpd_phase`** (labeled/accept/transit/pickup/delivered); **não** no CHECK de `orders.status`. UI: `orderStatusDisplayPhrase` com Aceite / Em trânsito / Disponivel no ponto / Entregue |
| Cron hand auto-conclude (C3: `o.updated_at`) | **FIXED em PROD** + prova de idempotência com ROLLBACK |
| Guest hand confirm (`delivered_at` bare) | **FIXED em PROD** (mesmo patch; coluna inexistente) |
| Soft-hold 300 | **Não reintroduzido** |
| GO comercial | **Não declarado (NO-GO)** |

---

## 1. Schema check (antes do fix)

`information_schema` em PROD (prova `A2_310_PROBE_VERIFY.json`):

- `updated_at` = **false**
- `delivered_at` = **false**
- `shipped_at` / `created_at` / `dpd_delivered_at` / `dpd_phase` = **true**

O cron activo `batata_auto_conclude_delivery` (`*/15`) falhava em todas as corridas recentes com:

`ERROR: column o.updated_at does not exist` em `coalesce(o.shipped_at, o.updated_at, o.created_at)`.

O SELECT rebenta antes de qualquer `UPDATE` → ciclo mão/entregue não fecha por este caminho; também não liberta carteira por aqui. Confirmado C3/A4 309; reconfirmado nesta missão.

A função ainda escrevia `delivered_at` (coluna ausente). O RPC `batata_guest_confirm_hand_receipt` tinha o mesmo write.

---

## 2. Fix aplicado (PROD)

Patch: `A2/patches/20261202183000_a2_310_auto_conclude_schema_align_batata.sql`

Alterações mínimas (sem criar colunas, sem regras comerciais novas):

1. **`batata_auto_conclude_delivery_cron`**
   - mão `enviado` > 3d: `coalesce(shipped_at, created_at)`
   - qualquer `entregue` > 7d: `coalesce(dpd_delivered_at, shipped_at, created_at)`
   - `UPDATE` só `status = 'concluido'` (sem `delivered_at`)
2. **`batata_guest_confirm_hand_receipt`**
   - `UPDATE` só `status = 'concluido'` (remove write a `delivered_at`)

SHA-256 após apply:

| Função | SHA-256 |
|---|---|
| cron | `9849d9626da95306fa3509eeb083335e41aa514ba8fc8983357177b07d23442f` |
| guest confirm | `0dfb2be3fae7f590d91b6ad6d73163d0de4e73b6a839f0da9362beeebe8cd901` |

Job cron mantido: `*/15 * * * *` → `select public.batata_auto_conclude_delivery_cron(50);` · `active=true` · EXECUTE só `service_role`.

---

## 3. Idempotência — sem forçar encomendas existentes

Prova: `A2_310_APPLY_IDEMPOTENCY_PROOF.json`

Há **3** candidatos naturais (não forçados) — `entregue` desde 2026-10-26, método vazio, sem `dpd_delivered_at`, sem refund, wallet release null:

- `c437cfb4-6332-456d-a391-9907a7ce7f45`
- `d02ec800-578d-4f4c-8539-07b9912af48a`
- `361b30cc-f917-436f-870c-8805076e42d4`

(São os órfãos já notados na 309 A4 — não são ciclo DPD.)

Método de prova:

1. `BEGIN`
2. `select batata_auto_conclude_delivery_cron(50)` → `{ok:true, concluded:3}`
3. mesma chamada → `{ok:true, concluded:0}`
4. terceira → `{ok:true, concluded:0}`
5. `ROLLBACK`

Resultado: statuses voltam a `entregue`. **Nenhuma mutação permanente** nesta prova. Idempotência = **PASS**.

Nota operacional: o próximo tick natural do job `*/15` **vai** concluir estes 3 em definitivo (comportamento correcto do cron após o fix). Não os forcei; não os reescrevi para os tornar elegíveis. A1/finance: libertação de carteira pode disparar nessas 3 linhas no próximo ciclo.

---

## 4. Correções acumuladas — verificação (leitura PROD)

| Correcção | Evidência |
|---|---|
| Stock holder (`v_own_hold`) | Guarda PROD sha `22be96ff…` contém `v_own_hold` + `v_own_hold_prod` |
| Opacity | Comentário/bypass em `batata_live_item_stock`; `available` = total − blocked − reserved_accepted (**pending não subtrai**) |
| 45 min pending sem bloqueio | `batata_reserve_with_policy` grava `expires_at` +45 min em `PENDING_APPROVAL`; 0 `pending_soft_hold` no motor |
| Atomic revalidation | `batata_commerce_checkout_begin`: advisory lock + `FOR UPDATE` + `stock_race_lost` |
| Hand delivery | RPC mark enviado + cron/guest conclude (cron/guest agora schema-aligned) |
| DPD intermediates | CHECK `orders_dpd_phase_chk`; Dart `lib/order_cancel_eligibility.dart` frases Aceite / Em trânsito / ponto / Entregue |

**Não é PASS funcional de ecrã/directo:** 0 lives activas (85 ended + 4 draft). Sem reabrir soft-hold 300. Sem #60.

---

## 5. O que não fiz

- Não mobilizei C3.
- Não liguei DPD comercial / tracking sync / ship_by comercial.
- Não forcei `expires_at` / status / fases em encomendas para «criar» elegibilidade.
- Não declarei GO.
- Não limpei dados em massa.
- Não toquei em Stripe LIVE.

---

## 6. Ficheiros

```
00-fleahub-zips/310-work/A2_REPORT.md          ← este relatório
00-fleahub-zips/310-work/A2/patches/20261202183000_a2_310_auto_conclude_schema_align_batata.sql
00-fleahub-zips/310-work/A2/provas/A2_310_PROBE_VERIFY.json
00-fleahub-zips/310-work/A2/provas/A2_310_ELIGIBLE_CANDIDATES.json
00-fleahub-zips/310-work/A2/provas/A2_310_APPLY_IDEMPOTENCY_PROOF.json
00-fleahub-zips/310-work/A2/provas/A2_310_POST_VERIFY.json
00-fleahub-zips/310-work/A2/provas/fn_*_BEFORE.sql / fn_*_AFTER.sql
tool/reports/mission-310/A2/                   ← espelho scripts + provas
```

---

## Resumo

Schema confirmado sem `orders.updated_at`/`delivered_at`. Cron de fecho em mão alinhado e aplicado em PROD `bpmp…`. Idempotência provada (3→0→0) com ROLLBACK — sem forçar encomendas. Titular / opacity / 45 min / revalidate / hand / fases DPD reconfirmados por leitura. Soft-hold 300 ausente. NO-GO mantido.
