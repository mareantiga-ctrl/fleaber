# RECOMENDAÇÕES C1 — 245 C6

## BATATA — obrigatório (não ignorar)

- **Não remover, desactivar nem substituir** funcionalidades já PASS em QA.
- **Alterações mínimas** só nos ficheiros necessários ao bug; não refactorizar «por limpeza».
- **Não atalhar** fluxos; **não mexer** live player/Arena/Mux/LiveKit sem combinar.
- Criar sheet → `FleaberCreateSheet`; CTAs → `FleaberPrimaryButton`; sombras → `FleaberElevation`.
- **Não reabrir** buracos de segurança (RLS, refund seller-only, dpd_service='hand' CHECK, free-ship modality).
- Sem directo aberto ao editar; sem Stripe LIVE/DPD.
- Antes de entregar: `flutter analyze` nos ficheiros tocados; listar anti-regressões.

### PASS que não podem regredir
F-001/002 free-ship mismatch · F-005 hand RPC · F-008 Connect · F-009 chat · F-019 pickup quote · F-021 pairing · F-022 reconcile · F-025/026 refund/webhook · 242 hand dpd null · 244 bundle persist.

## P1 imediato
1. **F-012** — Incluir `cancelado_reembolsado` em `no_reopen` / guards de transição para unpaid; bloquear PATCH status por JWT para esse valor excepto service_role.
2. **F-013b** — `batata_set_order_delivery_home`: gate `already_paid` / status denylist igual a hand; não usar GUC para contornar freeze pós-pago. Alinhar pickup.

## P2
3. **F-003/004/020** — Allowlist métodos no quote/begin; `ctt`/`correios` → `invalid_shipping_method` ou mapear path DPD+peso.
4. **F-011** — Seller não PATCH `delivery_*`.
5. **F-006** — SMTP/GoTrue ou documentar WONTFIX com Edge-only recover.
6. **F-007** — Allowlist `fleaber://` paths concretos.
7. **F-017** — Rate-limit guest revoke.

## NOT_TESTED a priorizar na próxima ronda
NT-01 expire TOCTOU · NT-02 bundle seal · NT-03 Hub returnTo.
