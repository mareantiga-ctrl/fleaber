# Subagente C — Falhas / bloqueios

## C-F1 — Confirmar compra falha sem feedback no ecrã (P0)

**Contexto:** `sku-main` 15 € · Pickup seleccionado · Confirmar.  
**Log:** «Este artigo já não está disponível… abre Encomendas e Compras…»  
**UI:** sheet Checkout permanece; **sem** snackbar (`SC_23_confirm2_sm.png`).  
**Encomendas:** sem reserva pendente retómavel para esse artigo (`SC_24*`) — copy do log **enganosa**.  
**Stock UI:** detalhe ainda mostra «5 unidades» + Comprar agora (`SC_25*`).

## C-F2 — Pickup UI vs submit (P1)

Pickup «Locker Estacao CP Cais do Sodre» seleccionado; total log **19,54 €** (compatível com Pickup+seguro) mas `shipping_method":"carrier"` no FleaberLog (`SC_23_logcat`).

## C-F3 — Portes diferentes por vendedor/artigo (P2 / info)

Ana Marques: casa 4,49 / Pickup 2,99 · Lagostina/Mariana: 5,99 / 3,49 — documentar; pode ser peso/escalão.

## C-B1 — Liquidação Stripe TEST

Stripe abriu (Lagostina mão 71,53 €) — **NEED_JOAO** para pagar e validar retorno à app.
