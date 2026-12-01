# F-A3-303-BOTOES-CICLO-LARGOS

**Severidade:** P2 UX · **Estado:** FAIL → **C1**  
**Provas:** `303_P055_Chat_Enviado_BotoesLargos_01.png` · `_02.png` · owner #55

## Visto (passo 1 ciclo OK)
- Texto: «O vendedor confirmou o envio da encomenda.»  
- CTAs: **Confirmar receção da encomenda** (teal cheio) + **Ver seguimento DPD** (outline) — **muito largos** (quase 100% da coluna).

## Pedido owner → C1
1. **Uniformizar** largura/altura com as alterações recentes do Hub (botões «menos largos»).  
2. Analisar tokens: `FleaberPrimaryButton` (h48, r16, teal `0xFF007782`) / `.compact` / outline secundários — **não** reinventar `FilledButton.styleFrom` solto.  
3. Aplicar no chat ciclo (`chat_page_widget.dart` ~Confirmar receção / Ver seguimento DPD) e painéis relacionados (`order_post_purchase_panel.dart`).  
4. No **ZIP C1**: prints de **todas as variantes** de botão após a alteração (primary, outline, compact, ciclo encomenda, etc.) para o **auditor** verificar.

## Nota ciclo
Passo 1 funcional **PASS** (enviado visível). Este finding é só UX botões.
