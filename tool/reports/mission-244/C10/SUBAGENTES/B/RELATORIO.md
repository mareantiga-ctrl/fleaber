# Subagente B — Marketplace (Missão 243-C10)

**Device:** JRK7AINR9DIJEQ8P · **App:** pt.fleaber.app · **APK:** 2047 (1.0.0)  
**Blind:** sem ler reports/ZIPs 239–242 · **Provas:** `tool/reports/243-c10-cego/PROVAS/SB_*`  
**Código/prod:** sem alterações · **Stripe:** não necessário nesta passagem (sem `NEED_JOAO`)

## Resumo

Marketplace abre, lista artigos com preços, e o detalhe mostra stock + CTAs. Pesquisa e coração (favorito) estão visíveis; pesquisa por query e toggle de favorito não foram exercitados até ao fim. «Conjuntos» aparece como título de artigo, não como secção/filtro dedicado.

## Checklist

| ID | Item | Resultado | Prova / notas |
|----|------|-----------|---------------|
| B-01 | Abrir tab Marketplace (~540,292) | **PASS** | `SB_01_before*` → `SB_02_marketplace*` — tab activa; placeholder search «Procurar artigo…» |
| B-02 | Listar produtos (grelha) | **PASS** | UI dump `SB_02`: `TESTE-C3-239-C sku-main` **15,00 €**; `sku-qty1` **12,00 €**; `Conjunto de Panelas Lagostina Ingenio 7 peças` · Satisfatório · **67,50 €** |
| B-03 | Abrir detalhe produto (disponível) | **PASS** | `SB_12_after_product_tap*` — `TESTE-C3-239-C sku-main` · Stock **5 unidades** · **15,00 €** · desc. seed · Ana Marques |
| B-04 | CTAs no detalhe (disponível) | **PASS** | `Contactar` · `Fazer proposta` · `Comprar agora` (`SB_12*`) |
| B-05 | Detalhe artigo vendido | **PASS** | `SB_18_mkt*` — `sku-qty1` · **12,00 €** · badge/CTA **Vendido** · heart · Ana Marques |
| B-06 | Detalhe Lagostina (foto real) | **PASS** | `SB_22_mkt_final*` — **67,50 €** · Stock **1 unidades** · Satisfatório · `Fazer proposta` / `Comprar agora` · heart · Mariana Soares |
| B-07 | Preços na grelha | **PASS** | 15,00 € / 12,00 € / 67,50 € visíveis (`SB_02*`) |
| B-08 | Stock na grelha | **NOT_TESTED** | Stock só visto no detalhe (5 / 1 / Vendido) |
| B-09 | Pesquisa (campo presente) | **PASS** | «Procurar artigo…» no Marketplace (`SB_02*`); em Diretos é «Procurar vendedora…» (`SB_01*`) |
| B-10 | Pesquisa funcional (query + resultados) | **NOT_TESTED** / **PARTIAL** | Campo tocado; sessão desviou para perfil/chat — submit não validado |
| B-11 | Favoritos (ícone) | **PASS** | Heart nos cards (`SB_02*`) e no detalhe (`SB_12*`, `SB_18*`, `SB_22*`) |
| B-12 | Favoritos (toggle / lista) | **NOT_TESTED** | Ícone não ativado de ponta a ponta |
| B-13 | Conjuntos (secção/filtro) | **NOT_TESTED** | Sem tab/filtro «Conjuntos» na grelha |
| B-14 | Conjuntos (produto nomeado) | **PASS** | Artigo «Conjunto de Panelas…» na grelha + detalhe (`SB_02*`, `SB_22*`) |
| B-15 | Imagens catálogo | **PARTIAL** / ver FALHAS | Placeholders nos seeds; Lagostina com foto real |
| B-16 | Checkout / Stripe | **NOT_TESTED** | Fora de âmbito browse; sem NEED_JOAO |

## Observações de navegação (auditoria)

1. **1.º tap no card da grelha** (`SB_03*`) abriu player **GRAVADO** (agostinhomarina334) em vez do detalhe — ver FALHAS B-F3.
2. Detalhe válido obtido via **perfil público → Marketplace** (`SB_10*` → tap produto → `SB_12*`) e depois Lagostina (`SB_22*`).
3. **Efeito colateral:** tap ~540,292 enquanto o ecrã era chat de encomenda activou «Cancelar encomenda» (`SB_07*` / `SB_09*` / `SB_14*` mostram cancelamento/reembolso em `sku-qty1`). Não era o objectivo do teste.
4. UIAutomator dump falhou intermitentemente; screenshots + dumps bem-sucedidos foram a fonte de verdade.

## Preços / stock / CTAs (referência)

| Artigo | Preço | Stock / estado | CTAs |
|--------|-------|----------------|------|
| TESTE-C3-239-C sku-main | 15,00 € | 5 unidades | Contactar · Fazer proposta · Comprar agora |
| TESTE-C3-239-C sku-qty1 | 12,00 € | Vendido | CTA «Vendido» |
| Conjunto Lagostina Ingenio 7p | 67,50 € | 1 unidade · Satisfatório | Fazer proposta · Comprar agora |

## Provas principais

- Grelha: `SB_02_marketplace.png` (+ `_sm.png`, `.xml`)
- Detalhe disponível: `SB_12_after_product_tap.png`
- Detalhe vendido: `SB_18_mkt.png`
- Detalhe Lagostina: `SB_22_mkt_final.png`
- Antes / Diretos: `SB_01_before.png`
- Player inesperado: `SB_03_product_detail.png`
