# F-A3-303-SACO-COPY-NESTE-LIVE

**Severidade:** P1 · **Estado:** FAIL residual (herda `F-A3-3011-SACO-COUNT`)  
**Prova owner:** `provas/owner/prints/303_P031_Saco_Copy_NesteLive_01.png` · #31

## Esperado
Painel «O teu saco» distingue unidades **desta live** vs **total no saco**  
(`0 neste live · N no saco` ou `N artigo(s) nesta live.`).

## Visto (GRAVADO Hub, logado, pós-Reservar)
- Toast: **Reserva aceite — A tua reserva aguarda preço do vendedor**
- Corpo «O teu saco»: **ainda sem artigos neste live…**
- CTA: **Abrir saco**
- **Não** aparece `0 neste live · N no saco`

## Nota
Código C1-302 em `fleaber_live_player_widget.dart` (`bagState`) prevê a distinção; no ecrã owner a via dual-count não dispara / contagem desta live fica 0 apesar do toast.

## #32 (abrir saco) — confirma mismatch
- Sheet: **1 artigo · 1 unidade**; SKU = «Produtos desta live»; «Reserva aceite — Tens 5 dias para pagar»; Pagar.
- Painel lateral (atrás): continua **ainda sem artigos neste live**.
- Prova: `303_P032_AbrirSaco_Contagem_01.png`
