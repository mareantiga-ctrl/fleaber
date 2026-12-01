# F-A3-3011 — Saco: «0 neste live» vs «1 artigo» ao abrir

**UTC:** 2026-11-30T08:01Z · **Severidade:** P1 UX  
**Classificação:** **FAIL** (owner; não FP automação)

## Visto (owner)
- Antes / painel no contexto do **gravado**: mensagem tipo vazio («Ainda sem artigos neste live…» / contagem 0).
- Após **Abrir cesto/saco**: cabeçalho **«No saco (1 artigo - 1 unidade)»** com `QA2953-S3-aku556` (ou similar) **2,50 €** + botão **Pagar**.
- Toast: «Reserva aceite — A tua reserva aguarda preço de vendedor».

Print: `provas/owner/OWNER07_SACO_COUNT_MISMATCH.png`

## Leitura
Dois contadores misturados: **saco do live actual** (vazio neste gravado) vs **saco global** (1 unidade de outro artigo/contexto). A UI comunica «0» e depois «1» sem explicar a diferença → defeito de clareza / badge.

## Reteste C1
Com artigo no saco global e 0 no live aberto: o resumo junto a «Abrir saco» no player deve reflectir o total global **ou** dizer explicitamente «0 neste live · N no saco».
