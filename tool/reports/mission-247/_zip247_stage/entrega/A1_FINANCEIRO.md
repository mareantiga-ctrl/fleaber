# A1 — Relatório financeiro (sem PII / IDs mascarados)

Fonte: `provas/a1/` · PROD RO · 2026-11-13

## Acesso Stripe
| Item | Valor |
|------|-------|
| sk_test local | **AUSENTE** |
| CredMan Live | `FleaberStripeSecretLive` presente (não usado em objectos cs_test_) |
| Deploy Edge probe | **PROIBIDO** (STOP PROD Edge) |
| Classificação | `BLOCKED_EXTERNAL_EVIDENCE` |

## Tabela (resumo)

| Caso | Encomenda | Discrepância BD | Stripe | Correção proposta | Risco | Estado |
|------|-----------|-----------------|--------|-------------------|-------|--------|
| N01 | a10eae79… | pago + refund_id; refunded_at null; wallet_release null | bloqueado | → cancelado_reembolsado se refund succeeded | HIGH | BLOCKED_EXTERNAL_EVIDENCE |
| N02 | attempt 47940651… | timed_out; PI/CS null; order tem PI/CS/refund | bloqueado | mirror RPC 94702 | MED | BLOCKED_EXTERNAL_EVIDENCE |
| N03 | 44bed8e6… | S2H pago sem line1/city/country | bloqueado | ops: contacto/refund; código 94601 | HIGH | BLOCKED_HUMAN_ACTION |
| N04 | e4af68b6… (+4) | amount_paid null; método App | bloqueado | classificar + preencher de attempt | MED | BLOCKED_EXTERNAL_EVIDENCE |

Scripts idempotentes: `a1_heal_scripts_dryrun.sql` (sempre BEGIN/ROLLBACK por defeito).
