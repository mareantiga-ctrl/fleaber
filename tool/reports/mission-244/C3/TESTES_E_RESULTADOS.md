# TESTES E RESULTADOS — C3-243

## Baseline

| Teste | Resultado |
|-------|-----------|
| APK 2047 | PASS |
| Hub 237 | PASS |
| Order `d896fe22` 13,25€ pago hand + PI/CS | PASS |
| Android Encomendas→Comprado 13,25€ | **PASS** (adenda D) |
| Begin mão | PASS |
| verify_cron | PASS |
| FP mig 93300–93600 | PASS COM AVISO |

## Subagentes (final)

| Sub | Veredicto | Destaque |
|-----|-----------|----------|
| A | PARTIAL | P0 PASS; GoTrue P2 |
| B | **PASS** 10/10 | carrier+refund+replay |
| C | **FAIL** | **C4** P0 conjuntos |
| D | PARTIAL | 13,25 PASS; A5 PARTIAL |
| E | **PASS COM AVISO** | ledger/PITR avisos; queue=35 |

## Adendas

Ver `ADENDA_POS_FREEZE.md`. Cego original preservado.
