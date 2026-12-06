# C1/A4 — Distribuição Missão 311 → A1 / A2 / A3

**Data:** 2026-12-03 Europe/Lisbon · A4 Phase1 intake  
**Matriz:** `docs/c1-311-matriz-implementacao.md`  
**Pack 309:** `00-fleahub-zips/309-C3-RETOMA-AUDITORIA-INDEPENDENTE-INTEGRAL-POS-3102.zip`  
**NO-GO** · phones/install **hold** até pausa C3 coordenada (A3 code-only até janela C1)

---

## A1 — Arquitetura, BD, segurança, identidade

| ID | Prioridade | Pedido |
|---|---|---|
| AD-311-01 | P0 | Contrato público unificado App↔Hub (mesma oferta) |
| AD-311-02 | P0 | Eliminar bloqueio comercial por `hub_published` |
| AD-311-03 | P0 | Handle ausente não bloqueia publish/venda/aparição; fallback sem PII |
| F-309-004 | P0 | Guest PDP Hub coerente com listagem (RLS/view/IDs) — com A3 UI |
| HOLD-12845 | P1 | Confirmar caminhos débito sob under_review; **não** clear risco |
| HOLD-48FBE | P2 | Stripe proof opcional se Master pedir; **nunca** confirm receipt |

**Fora A1:** UI rifa, tip grant (A2), live-end player (A3).

**Anti-regressão:** RLS privacidade; sem expor full_name/email; PROD only; sem reabrir TEST.

---

## A2 — Backend comercial, stock, pagamentos, tips, rifas

| ID | Prioridade | Pedido |
|---|---|---|
| F-309-001 | P0 | Gorjeta 400: permissões `batata_create_live_tip_pending` + fluxo cartão; erro humano |
| AD-311-04 | P0 | Sunset rifas (RPC create/draw off ou guard; histórico RO) |
| F-309-007 | P1 | Histórico rifa sem PII `full_name` se ainda exposto |
| F-309-005 | P1 | Mark-enviado DPD ≠ mão (RPC + contrato chat) — com A3 |
| F-309-006 | P1 | Verificar cron conclude em PROD + gesto quando houver amostra |
| F-A4-301-003 / 004 / RT-F-A4-297-001 | P1 | Stock titular/terceiro — prova funcional |
| REG-311-TIPS / REG-311-PAY | P0/P1 | Tips e Stripe TEST sem regressão pós-sunset |

**Proibido:** crédito sem pagamento; Stripe LIVE; DPD comercial; FIXED→PASS.

---

## A3 — Android, Hub, UI, paridade, live-end

| ID | Prioridade | Pedido |
|---|---|---|
| F-309-002 | P0 | Comprador: AO VIVO → GRAVADO/sair quando live `ended` |
| F-309-003 | P0 | Vendedor pós-terminar: resumo/Home (não só player GRAVADO) |
| AD-311-04 | P0 | Remover/ocultar CTA «Nova Rifa» e buyer raffle entry; histórico se existir |
| AD-311-01 | P0 | Paridade superfícies marketplace/diretos/gravados/checkout App↔Hub |
| F-309-004 | P1 | Guest ficha Hub UX alinhada ao fix A1 |
| F-309-005 | P1 | Chat: botão DPD chama caminho certo |
| REG-311-RES | P0 | Reservas/chat intactos após live-end + sunset |

**Hold:** install APK/Hub publish só após pausa C3 coordenada por C1.

---

## A4 — transversal (este agente)

1. Manter matriz C1  
2. Revisão cruzada quando A1–A3 marcarem FIXED_*  
3. Provas manuais históricas: válidas vs reteste (ver HANDOFF)  
4. Draft `docs/HANDOFF_C3.md`  
5. Estrutura ZIP `311-C1-UNIFICACAO-COMERCIAL-APP-HUB-E-CORRECOES-309.zip` (C1 embala)

---

## Ordem sugerida (sem bloquear peers em paralelo)

1. A1 inventário `hub_published`/handle/RLS guest  
2. A2 tip GRANT + raffle sunset backend  
3. A3 live-end + UI raffle remove (code)  
4. A4 crosscut em cada FIXED_IN_REPO  
5. Builds/install só em janela C1+C3 pause
