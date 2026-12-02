# F-A3-3011 — «Ver reservas» (Facebook) abre o mesmo saco Fleaber

**UTC:** 2026-11-30T08:04Z · **Severidade:** P1 UX / navegação  
**Classificação:** **FAIL** (owner)

## Owner
- Carregou em **Ver reservas** / fluxo «Compraste num direto do Facebook?»
- Abre o **mesmo painel do saco** («No saco (1 artigo…)», QA2953 ~2,50 €, Pagar).
- Owner: **não fez reservas Facebook**; o texto sugere que são do Facebook → confuso / incorrecto.

Print: `provas/owner/OWNER08_FB_RESERVAS_ABRE_SACO.png`

## Nota
Pedido C3 #8 era **As tuas encomendas**; o owner usou o atalho Facebook e descobriu este defeito (válido).

## Reteste C1
«Ver reservas» Facebook deve listar só reservas FB (ou ecrã dedicado vazio) — **não** reabrir o saco Fleaber genérico sem rótulo claro.
