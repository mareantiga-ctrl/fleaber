# RELATÓRIO CEGO — Missão 245 C8 Ultra Red Team (lógica & arquitectura financeira)

**Data:** 2026-11-12 · **Baseline:** APK 2048 · Hub 244.2 · PROD pós 244/244.1 (migs 94400–94410)
**Modo:** auditoria independente, sem correcções, sem migrations, sem Stripe LIVE, sem DPD comercial.
**Método:** mapa de estados → hipóteses novas (não reteste mecânico 243) → probes RO PROD + RPC quote isolado → variantes → saturação.

## Veredicto

# NO-GO

Fundamento: pelo menos **um P0 financeiro de estado** confirmado em PROD TEST data (`pago` + `stripe_refund_id` sem terminal reembolsado), com stock aplicado e attempt dessincronizado; mais P1 em S2H sem morada, `pago` sem `amount_paid_cents`, e holds com status mentiroso (janela phantom em `held_qty`). Fixes 244 fecharam os P0 da 243 (queue/expire GC, cancelado+refund, quote hand/pickup), mas abriram/exuseram **gaps adjacentes** no ciclo refund e reconcile attempt↔order.

## O que fechou (244) — não é achado novo

| Tema 243 | Estado pós-244 |
|----------|----------------|
| Expire queue ~35 | **0 open** |
| cancelado+paid+refund | **0**; existe `cancelado_reembolsado` |
| Quote hand via modality | **fail-closed** modality_method_mismatch |
| Pickup sem ref | **pickup_point_required** |
| Bundle confirm cents NULL | fora do censo actual (bundles recentes OK na amostra) |

## Falhas novas (resumo)

| ID | Sev | Título |
|----|-----|--------|
| F-245-N01 | P0 | pago + stripe_refund_id sem cancelado_reembolsado |
| F-245-N02 | P1 | attempt timed_out vs order com PI/CS/refund |
| F-245-N03 | P1 | S2H pago sem morada (×2) |
| F-245-N04 | P1 | pago amount_paid null + stock (+ delta peso) |
| F-245-N05 | P1 | hold active+released_at; held_qty ignora released_at |
| F-245-N06 | P2 | pago stripe sem pi_/cs_ |
| F-245-N07 | P3 | wallet lab balance≠ledger |

Detalhe: `03_FALHAS.md`.

## Cadeia causal N01 (principal)

1. `refund-order` cria refund Stripe e **persiste cedo** `orders.stripe_refund_id` (anti-mint seller).
2. Chama `finalize` → deve pôr `cancelado_reembolsado`.
3. Se finalize falha (`refund_pending_reconcile`), fica **pago+re_***.
4. Heal 94410 só cobre status=`cancelado`, não=`pago`.
5. Resultado observado: order a10eae79… ainda `pago`, refund presente, stock=1, S2H sem morada, attempt `timed_out` sem pi no attempt.

## Não testado (explícito)

Ver `04_NAO_TESTADO.md`.

## GO criteria (para reavaliar)

- 0 orders `pago` com `stripe_refund_id`
- 0 S2H pago/enviado sem morada
- 0 pago com amount_paid null (ou política legada documentada + excluída)
- held_qty exige `released_at IS NULL` (ou holds nunca ficam active+released)
- attempt backfill quando order já pago+pi_
- Reconcile job para `refund_pending_reconcile` comprovado

## Proibição cumprida

Sem writes em produção, sem LIVE charges, sem expedições comerciais, sem publish.
