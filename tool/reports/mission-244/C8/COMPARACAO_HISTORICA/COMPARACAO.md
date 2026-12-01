# Comparação histórica (pós-freeze cego)

Fontes: README + extractos 239 / 240 / 241 / 242. Achados cegos **não** foram reescritos.

## Quatro P0 do 242 — prova independente nesta ronda

| P0 242 | Claim 242 | Prova independente 243 | Estado 243 |
|--------|-----------|------------------------|------------|
| A mão/CHECK | FIXED_PROD | Não retestado begin `mao` nesta ronda | **NOT_RETESTED** |
| B bundle total_eur | FIXED_PROD | Não retestado INSERT hostil | **NOT_RETESTED** |
| C settle LIVE sticky | FIXED_DEPLOYED | Sem GO LIVE; não e2e | **NOT_RETESTED** (STOP) |
| D expire vê cs_ em orders | FIXED_PROD+DEPLOY | Zombies holds expired=0; código 935 presente; **fila 35 órfã** | **PARTIAL** — predicado melhorou; **compensação Edge falha** |

Conclusão: **não assumir os quatro P0 resolvidos**. A/B/C sem prova desta ronda; D só parcialmente (SQL OK, reconciliação Edge **não**).

## Mapeamento cego 243 ↔ histórico

| Cego 243 | Relação |
|----------|---------|
| N01 fila não drenada | **NOVO** / adjacente a 241 RT-P0-03 + 242 P0-D — efeito colateral operacional |
| N02 cancelado+pago | Relacionado 240 F240-001 legado + race expire; **amostra fresca** com refund |
| N03 gap order↔attempt IDs | Exactamente a classe que 242 tentou fechar (mirror); residual evidenciado |
| N04 GC queue | **NOVO** |
| N05 verify_cron falso-positivo | 242 P1-CRON “FIXED” — verify ok:true **mas** fila estagnada |

## Veredicto cruzado

239–242: NO-GO comercial.  
243 cego: **NO-GO reforçado** por falha de drenagem da fila expire e estado monetário terminal ambíguo, mesmo após consolidação 242.
