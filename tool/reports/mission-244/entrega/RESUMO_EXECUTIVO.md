# Resumo executivo — ZIP 244 C1 correção achados 243

**Data:** 2026-11-12  
**Fontes:** auditorias 243 C3/C6/C7/C8/C10 + H-01…H-05 João + pendências Hub/gravados  
**Baseline pré:** APK 2047 · Hub 237 · migs ≤93600 · ZIP 242  

## Veredicto: **NO-GO comercial** (missão de correção concluída no âmbito técnico)

Correcções P0/P1 prioritárias aplicadas em PROD (SQL+Edge) e código Flutter local.  
**Não** publicado APK/Hub. **Não** Stripe LIVE / DPD comercial.

## Correções chave

| Área | Estado |
|------|--------|
| P0 portes DPD=0 via modality hand | **FIXED_PROD** `94400` — `modality_method_mismatch` |
| P0 conjuntos confirm-quote cents NULL | **FIXED_PROD** `94401` — GUC + cents na BD |
| P0 fila expire órfã (~35) | **FIXED_PROD+EDGE** `94402` + deploy reconcile — GC **35** |
| P1 pickup quote morto | **FIXED_PROD** `94403` — `pickup`+PUDO → 299¢ |
| P2/P3 pairing anon + chat spoof + order_paid | **FIXED_PROD** `94404` |
| H-01…H-05 + Back GRAVADO + snackbar stock | **FIXED_CODE** Flutter (requer rebuild APK) |
| Gravados Home vs Hub filtro | **FIXED_CODE** Home inclui `cancelled` |
| Hub version/embed/manifest | **NÃO PUBLICADO** (precisa autorização) |

## Provas

`provas/apply_244_migrations.json` · `provas/p0_probes_244.json` — **PASS**

## Pedido ao João

1. Rebuild/instalar APK com fixes Flutter (notifs, seek, Back, snackbar).  
2. Autorizar publish Hub se quiserem fechar version.json 2047 + embed `hub.html` + manifest.  
3. Reteste device: notif mensagem → chat; Back GRAVADO → Diretos; scrubber VOD.

## STOP

Sem GO comercial.
