# VEREDICTO FINAL — C10 Missão 245

## **NO-GO / SEM GO** comercial e público

Baseline auditada em dispositivo e browser: **APK 2048** + **Hub 244.2**. Sem alterações a código/produção nesta missão.

| Critério | Estado | Notas |
|----------|--------|-------|
| Compra individual Stripe TEST (mão) | PASS caminho | Abre checkout TEST; **não** pago nesta ronda |
| Pickup DPD (fluxo real) | **FAIL P0** | UI OK; backend `invalid_shipping_method` + silêncio |
| Entrega casa Confirmar | NOT_TESTED | Evitado 2.ª reserva; UI opção visível |
| Catálogo Android ↔ Hub | **FAIL P0** | App cheia / Hub vazio |
| Encomendas Android ↔ Hub | **FAIL P0** | Lagostina só na app |
| Entrada `hub.html` | **FAIL P0** | Mensagem FTP ao utilizador |
| Navegação Gravado Back | PASS | Corrigido vs 243 |
| Notif → Encomendas | PASS | Corrigido vs 243 |
| Erros silenciosos checkout | **FAIL** | Pickup confirma sem feedback |
| Armadilha stock pós-Stripe | FAIL conhecido | Reserva pendente + cancel «já pendente» |
| stripe-success | FAIL conhecido | 404 |
| `#/marketplace` | FAIL novo | 404 |

### GO/NO-GO

**NO-GO** para lançamento público, Stripe LIVE e operações comerciais DPD/Pickup.

**Fundamento:** um método de envio promovido na UI (Pickup) falha no servidor sem mensagem; o Hub público não espelha catálogo nem encomendas da app; a URL `hub.html` continua a falhar. Correcções de navegação (Back Gravado, tap notif) não compensam estes bloqueios.

### Classificação resumida

| Tipo | IDs |
|------|-----|
| NOVAS P0 | F245-01, F245-03, F245-04 |
| CONHECIDAS P0/P1 | F245-02, F245-06, F245-07, F245-08 |
| NOVAS P1 | F245-05, F245-09, F245-10, F245-11 |
| MELHORIAS vs 243 | Gravado Back; notif deep link; version/manifest |

### Observação vs inferência

- **Observação directa:** logs adb, dumps UI, screenshots TCL, browser Hub.
- **Inferência:** Hub vazio/desync provavelmente filtro de dados ou projecto/env diferente — causa raiz **não** confirmada em código (proibido alterar).
- **Não testado:** registo/recuperação password completa, publicação anúncio, conjuntos, live AO VIVO, sessão expirada forçada.
