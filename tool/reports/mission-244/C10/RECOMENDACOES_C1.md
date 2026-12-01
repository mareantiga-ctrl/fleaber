# RECOMENDAÇÕES C1 — a partir de C10 243 (UX)

## BATATA — obrigatório

- Não remover funcionalidades já PASS (Encomendas no Perfil; Stripe mão; lista Pago/Cancelado).
- Alterações mínimas; sem mexer live player/Mux sem combinar.
- Não enfraquecer RLS para «facilitar» retoma de stock.

## Prioridade

1. **P0** Superfície de erro no Confirmar compra + retoma real da reserva em Encomendas (ou libertar stock) — alinha copy do log à UI.
2. **P0** Back no player GRAVADO deve `pop` para Diretos, não sair da task.
3. **P1** Deep link notificação → Encomendas e Compras; separar copy like vs pendente.
4. **P1** Hit-test Marketplace (card vs overlays GRAVADO); imagens seed.
5. **P1** Hub: alinhar `version.json` a 2047; corrigir embed `hub.html`; `manifest.json`.
6. **P1** Auditar Pickup seleccionado vs `shipping_method` no submit.
7. Reteste A5 device após fixes; não reabrir buracos 242.

## Anti-regressão PASS

- Compra mão Stripe TEST · Encomendas Pago · Perfil Favoritos/Encomendas · Sino→Notificações · X no GRAVADO.
