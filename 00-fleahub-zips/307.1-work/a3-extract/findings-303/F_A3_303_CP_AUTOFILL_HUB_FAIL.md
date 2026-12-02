# CP → localidade — Hub FAIL / App PASS

**Estado:** FAIL Hub (owner #23) · App **PASS** (owner)  
**Print:** `provas/owner/prints/303_P023_CP_Autofill_Hub_FAIL_01.png`

## Visto
- Hub Definições → Morada: CP preenchido (ex. `2600-660`), **Localidade vazia**.
- Owner: na **app** o autofill **funciona**.

## C1
Corrigir caminho **web/Hub** (`conta_definicoes` / `lookupPtPostal` / Edge) — app já OK. Não marcar 302 como resolvido neste item.
