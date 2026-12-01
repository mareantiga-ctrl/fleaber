# Ver reservas (Facebook) → saco Fleaber

**Estado:** FAIL confirmado owner #25 (pós-302)  
**Severidade:** P1 · **Elevação:** C1 + **Master control** (arquitectura)  
**Print:** `provas/owner/prints/303_P025_FB_VerReservas_AbreSaco_FAIL_01.png`

## Owner (16:26Z)
Carregou **Ver reservas** (contexto Facebook) num GRAVADO. Abriu **«O teu saco»** com 1 artigo / Reserva aceite / Pagar — **igual ao saco normal**.

## Esperado (arquitectura aprovada)
Separação clara:
- Reservas / fluxo **Facebook** → destino próprio.
- Saco Fleaber → compras/reservas Fleaber.

Não deve ser o mesmo sheet `_openLiveBagSheet()` / «O teu saco».

## Evidência técnica (A3 303)
Código ainda encaminha ambos para o mesmo saco (`hub_live_fleaber_layout` / A3 FAIL). Correção 302 (filtro `facebook_manual`) **não** resolveu o destino do botão.

## Pedido para reunião C1 + Master
1. Confirmar desenho: o que «Ver reservas» FB deve abrir.  
2. Se FB não está em produção nesta build: o botão não deve parecer Facebook nem abrir o saco.  
3. Fix sem enfraquecer isolamento FB ↔ Fleaber.
