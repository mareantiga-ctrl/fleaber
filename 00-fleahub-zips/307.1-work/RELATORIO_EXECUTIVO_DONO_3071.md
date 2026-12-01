# Missão 307.1 — relatório simples para o dono

**Decisão:** **NO-GO** (ainda)  
**Pagamentos:** só teste · **DPD comercial OFF**  
**Pacote:** FINAL após A1+A2+A3 (ver ZIP + SHA256)

## O que ficou claro na cobertura

A lista grande de testes da app **não é 927** — depois da auditoria 301 passou a **944**. No pacote 307.1 fica a reconciliação correcta **sem apagar** falhas antigas. Lista de trabalho **119**. Próximo manual C3: **#60 tips/rifas em directo**.

## O que já foi feito

- Cancelar/disputa (A1) aplicado; CPI redeployed.  
- Compra convidado Stripe TEST **liquidou** (`65a3bde8…` · **3,28 €** · stock vendido) — **PASS settle**.  
- Depois do pay o regresso às **Mensagens** falhou nesta volta → corrigido em código (PR #7); falta republicar Hub/APK e retestar.  
- DPD + 19 «mão» fechadas uma a uma + ciclo ordenado PASS (A2).  
- Hub no ar **307.1-C1** / build **3071**; `fleaber.pt/` **200** (já não 404); pesquisa «Artigos gravados».  

## O que ainda falta

1. **APK 3071 no TCL** — build falhou; telemóvel na **3040**.  
2. Hub a partir do código completo (levar return→Mensagens) + reteste C3.  
3. Stock «não encontrado» em directo (301) — aberto.  
4. Avaliar no telemóvel após entregue DPD.  
5. Fantasmas carteira 3×12,50 € — sem forçar saldos.

## Contagens

| Item | Nº |
|------|---:|
| PASS independente nesta fecho | **0** |
| Matriz | **944** |
| FAIL (proposta) | **62** |
| PARTIAL / BLOCKED | **45 / 16** |
| Worklist | **119** |
| Próximo manual | **#60** |

**Não** abrir ao público. **Não** activar DPD comercial.
