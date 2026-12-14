# Lista Owner — decisões aplicadas (português simples)

**Data:** 2026-12-14 ~14:55 Europe/Lisbon · **Sem C3 automático** · `goal_complete=false`

---

## A) Stripe TEST (3) — adiado
**LM-00683 / 684 / 719** — Falta provar cancelar→expirar→retomar. **Tu + C3 mais tarde.** C1 não corre agora.

## B) DPD (13) — desligado / NO-GO
Etiquetas/portes **OFF** até preparação de lançamento. **Não ligar agora.**

## C) Dinheiro antigo (8) — deixar
Encomendas órfãs/TEST: **não curar**. Apagar na limpeza pré-lançamento. A **lógica** de dinheiro já está corrigida em código (FIXED_CODE).

## D) Plataforma (13)
- **PROD only** · TEST suspenso — aceite  
- Migrações 01225/01228 — pooler não mostra tracking; documentado (C1 não regulariza daqui)  
- Credenciais/secrets 01349/01561 — **esperar pré-lançamento**  
- Automações 01360 — **continuar OFF**  
- Timeouts 01371 — investigado: cron 7d OK, sem falhas; **sem fix**  
- JWT anon + Auth settings — **aceite** (SDK)  
- APKs velhos 01386 — **apagados** (~13 GB); ficou 3210 + backup 3201  
- Pooler 01396 — **continuar**  
- pg_net 01517 — C1 não consegue; precisa SQL como **supabase_admin** (ver `OWNER_DEFER_LIST_321.md`)

## E) iOS (2) — fase iOS
Team ID Apple: **só na fase iOS**.

## F) Retestes (2) — tu + C3 depois
**LM-00656 / 00894** — repetir mais tarde com Owner+C3 (PASS FIRME).

---

**Resumo:** `open_c1=0`. Nada de código C1 em atraso. Falta decisões/lançamento/Owner+C3.
