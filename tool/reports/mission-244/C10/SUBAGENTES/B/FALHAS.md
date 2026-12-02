# Subagente B — Falhas / avisos (243-C10)

## B-F1 — Placeholders de imagem no Marketplace (P1 UX) — FAIL

Cards seed `TESTE-C3-239-C…` sem fotografia (ícone caixa cinzenta). Grelha parece incompleta ao lado do Lagostina com foto real.  
**Prova:** `SB_02_marketplace_sm.png`

## B-F2 — Copy técnica de seed no catálogo (P2) — FAIL (dados)

Títulos `sku-main` / `sku-qty1` e descrições «seed product weight…» / «seed qty=1 concurrency» visíveis a utilizadores no detalhe.  
**Prova:** `SB_12_after_product_tap*`, `SB_18_mkt*`

## B-F3 — Tap em card Marketplace abriu player GRAVADO (P1) — FAIL / PARTIAL

Primeiro toque no card `sku-main` (centro ~190,662) abriu live/gravação `agostinhomarina334` («A carregar artigos…») em vez do ecrã **Detalhe**. Detalhe só foi obtido por outro caminho (perfil → Marketplace).  
**Prova:** `SB_03_product_detail*`, `SB_05_app_resume*`  
**Nota:** pode ser hit-test/overlay; reproduzir em sessão limpa.

## B-F4 — Sem secção/filtro «Conjuntos» na grelha — NOT_TESTED (feature)

Não há CTA/tab «Conjuntos» na Home Marketplace; só produto cujo nome contém «Conjunto…».  
**Prova:** `SB_02*`, `SB_22*`

## B-F5 — Pesquisa: só presença confirmada — NOT_TESTED (funcional)

Campo «Procurar artigo…» presente; query + lista de resultados **não** validados (navegação desviou).  
**Prova:** `SB_02*`; tentativas `SB_19*` / `SB_20*` sem resultado de search limpo.

## B-F6 — Favorito: só ícone — NOT_TESTED (funcional)

Heart visível em card e detalhe; estado filled / lista de favoritos **não** testados.

## Incidentes de sessão (não bug de produto confirmado)

- Cancelamento acidental de encomenda `sku-qty1` ao tocar ~540,292 com chat aberto (`SB_07*`, `SB_14*` — reembolso iniciado). Coordenada coincide com zona de «Cancelar encomenda».
- UIAutomator dump intermitente (`No such file`) — mitigado com retries + screenshots.

## Stripe / NEED_JOAO

**Não aplicável** nesta passagem (browse only; `Comprar agora` não exercitado).
