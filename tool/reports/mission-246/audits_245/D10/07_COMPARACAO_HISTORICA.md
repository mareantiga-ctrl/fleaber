# Comparação histórica (APÓS fase cega)

Fontes: `00-fleahub-zips/README.md`, keyword scan em packs 239–244 / redteam / auditoria-cega-240.  
As conclusões cegas **não** foram reescritas.

| Achado D10 | Classificação | Notas históricas |
|------------|---------------|------------------|
| F001 staging storage allowlist | **JÁ CONHECIDA / NÃO FECHADA** | Evidência em auditorias anteriores (`dispute_proof_url_ok` + host staging em provas 240/211). Ainda presente em PROD pós-244. |
| F004 holds `active`+`released_at` → held_qty | **NOVA** | Sem hits históricos a esta inconsistência de estado. Relacionada tematicamente a «holds/expire zombies» (234/243 C8) mas mecanismo distinto. |
| F002 `/fleahub/hub.html` & stripe-success 404 | **REGRESSÃO / DIVERGÊNCIA vs 244.2** | 244.2 afirma 200 nesses paths; stripe-success na **raiz** já usado em e2e 243. Path sob `/fleahub/` não encontrado como falha nomeada antiga. |
| F003 staging JWT no Hub JS | **NOVA / POUCO DOCUMENTADA** | Staging vs PROD aparece muito; embutir anon staging no bundle público 244.2 não apareceu nos hits. |
| F005 dualismo flags DPD | **JÁ CONHECIDA (parcial)** | Docs DPD referem gate env; BD `enabled=true` com nota OFF é drift actual. |
| F006 ops_env activa | **NOVA (higiene)** | Tabela conhecida; sessão órfã 6d não referida nos hits. |
| F007 expire queue tombstones | **VARIANT de JÁ CONHECIDA** | 243-C8/234: fila 35 «não drenada». Agora: processadas mas não apagadas — reclassificar ruído vs bug de drenagem. |
| F008 pago sem Stripe | **JÁ CONHECIDA (parcial)** | Temas «pago-sem-Stripe» em 240+. |
| F009 LRR pending stale | **NOVA / POUCO DOCUMENTADA** | |
| F010 body.weight_kg | **VARIANT** | Temas peso/fail-open em C7/C8; este fallback exacto no expedition. |

## Falhas sistémicas candidatas

1. **Config hardcoded a staging em defesas PROD** (F001, F003) — ambiente único mentalmente «staging-first».  
2. **Estados intermédios de checkout/holds sem invariantes DB** (F004, F007) — status flags vs timestamps desalinhados.  
3. **Dualismo de feature flags** (F005, F006) — BD note/env/ops_env sem painel único.

## Separação

- Fase cega: descoberta própria com provas em `PROVAS/`.  
- Esta secção: só classificação vs histórico, sem alterar severidades cegas.
