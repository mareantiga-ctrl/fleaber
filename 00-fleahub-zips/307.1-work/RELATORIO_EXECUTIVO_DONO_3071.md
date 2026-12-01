# Missão 307.1 — relatório simples para o dono

**Decisão:** **NO-GO** (ainda)  
**Pagamentos:** só teste · **DPD comercial OFF**

## O que ficou claro na cobertura

A lista grande de testes da app **não é 927** — depois da auditoria 301 passou a **944**. O ficheiro interno ainda estava atrasado em 927; no pacote 307.1 fica a reconciliação correcta **sem apagar** falhas antigas. A lista de trabalho de **119** itens mantém-se. O próximo teste manual quando houver C3 é o **#60 tips/rifas em directo**.

## O que já foi aplicado na base (produção)

- Correção das notificações de cancelar + permissões de provas de disputa (A1) — **aplicado**.  
- Colunas das fases DPD (A2) — **presentes** e reconfirmadas.  
- 19 encomendas «mão» em pago — **fechadas uma a uma** para enviado (A2; sem força em massa).  
- Ciclo DPD ordenado (aceite → trânsito → pickup → entregue) — **PASS** na base (×2).  

## O que ainda falta / está partido

1. Publicar o Hub de novo (o site ainda mostra carimbo 304) e a página inicial `fleaber.pt/` continua **404** — à espera do A3.  
2. Instalar APK **3071** no telemóvel (TCL) e retestar — à espera do A3.  
3. Stock em directo ainda responde «não encontrado» em artigos com quantidade (defeito antigo 301) — **não está resolvido**.  
4. Compra convidado completa — falta teste humano com cartão de teste.  
5. Botão Avaliar no telemóvel após entregue DPD — base pronta; falta reteste no device.  
6. Carteira com fantasmas 3×12,50 € — filtro no ecrã ≠ limpeza na base (sem forçar saldos).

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
