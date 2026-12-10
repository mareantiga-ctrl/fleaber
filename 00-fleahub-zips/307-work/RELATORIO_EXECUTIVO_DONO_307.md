# Missão 307 — relatório para o dono (linguagem simples)

**Data:** 1 Dez 2026 (Europe/Lisbon)  
**Decisão comercial:** **NO-GO** (ainda não abrir ao público)  
**Pagamentos:** só Stripe de **teste** · **DPD comercial OFF**

---

## Em uma frase

A equipa recuperou a documentação, cruzou tudo o que a auditoria 303 pediu com a reparação 304, e os agentes A1–A3 avançaram correcções novas — **mas nada disto está aprovado como “passou de ponta a ponta”**. Falta aplicar/publicar algumas peças e retestar no telemóvel/Chrome.

---

## O que já está melhor (código / provas técnicas — falta reteste)

- Convidado a ver fichas, conjuntos a pagar, cancelar sem erro de dinheiro, abandonar Stripe sem ficar “pendente eterno” (reparos 304).  
- Voltar do Stripe para **Mensagens** (A1).  
- Retomar pagamento depois da sessão expirar — lógica nova (A1; falta publicar função).  
- Ciclo DPD com fases (aceite / trânsito / ponto) na base e ecrãs (A2; falta redeploy + teste ordenado).  
- Proposta a abrir conversa certa; botões do ciclo menos largos; saco a distinguir “neste live” vs total; denunciar no telemóvel; código postal no Hub (A3 — parte precisa de publicar o site / um APK único).  
- Telemóvel TCL com app **3040**; site Hub com carimbo **304-C1** (confirmado A3).

## O que ainda bloqueia / está incompleto

1. Aplicar na produção a migração A1 (notificações de cancelar + provas de disputa).  
2. Republicar Hub (texto da pesquisa + página inicial `/`) e funções Edge.  
3. Garantir **um** APK/Hub com todas as alterações (há risco de ficarem espalhadas em ramos).  
4. Compra **convidado** nova de teste (humano + cartão teste).  
5. Ciclo DPD completo no ecrã com eventos de teste ordenados.  
6. ~19 encomendas “mão” presas em pago — tratar **uma a uma**, sem forçar em massa.  
7. Pedido **#60** tips/rifas **em directo** — ainda **adiado**.  
8. Decisão Master sobre «Ver reservas» Facebook (código alinhado ao desenho antigo; agenda ainda aberta).

## Contagens curtas (sem inventar PASS)

| O quê | Número |
|-------|-------:|
| PASS independente (auditoria cega nesta ronda) | **0** |
| Itens com correcção à espera de reteste C3 (ordem grandeza) | **~22** |
| Bloqueios apply/publish/redeploy | **4+** |
| Matriz cobertura (não mexer / não reduzir) | **927** linhas · **51** FAIL · **45** parcial · **16** bloqueados |
| Lista trabalho CSV | **119** linhas |
| Pull requests desta missão | **4** (#1 A4, #2 A1, #3 A3, #4 A2) |

## Próximo passo (ordem sugerida)

1. Aplicar migração A1 + republicar Hub + redeploy funções.  
2. Instalar APK completo num telemóvel.  
3. C3 (outro Cursor) retestar a lista do `AUDIT_HANDOFF.md` — **sem** marcar PASS só porque o código existe.  
4. Depois dos P0/P1: retomar **#60** tips/rifas em directo.  
5. Só então discutir GO comercial.

**Não** activar DPD comercial nem Stripe real nesta fase.
