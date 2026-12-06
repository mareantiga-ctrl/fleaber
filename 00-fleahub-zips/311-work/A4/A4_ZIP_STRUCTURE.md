# Estrutura alvo — `311-C1-UNIFICACAO-COMERCIAL-APP-HUB-E-CORRECOES-309.zip`

**Pasta destino:** `Desktop/Fleaber/fleaber/00-fleahub-zips/`  
**Sidecar:** mesmo nome + `.sha256`  
**Embalagem:** C1 pessoalmente · A4 prepara inventário e paths · **sem segredos / passwords / stream keys**

## Árvore proposta

```
311-C1-UNIFICACAO-COMERCIAL-APP-HUB-E-CORRECOES-309/
  LEIA-ME.txt
  HANDOFF_C3.md
  C1_REVISAO_PESSOAL.md
  A4/
    A4_REPORT.md
    A4_MATRIZ_IMPLEMENTACAO.md          ← cópia de docs/c1-311-matriz-implementacao.md
    A4_DISTRIBUICAO.md                  ← cópia de docs/c1-311-distribuicao-a1-a2-a3.md
    A4_CROSSCUT_REVIEW.md               ← quando peers FIXED
    A4_PROVAS_VALIDADE.md               ← secção §5 HANDOFF expandida
  A1/
    A1_REPORT.md
    provas/…
  A2/
    A2_REPORT.md
    provas/…                            ← tip grant, raffle sunset, stock
  A3/
    A3_REPORT.md
    provas/…                            ← live-end, UI raffle, paridade
  BASELINE/
    INTEGRITY_GATE_POS_3102.md          ← ref 309 (read-only copy)
    refs-309.txt                        ← SHA packs 309 + 310.2
  MIGRATIONS/                           ← só SQL aplicado nesta missão (se houver)
  EDGES/                                ← só diffs tip/pay se tocados (sem secrets)
```

## Fora do ZIP

- CredMan / `.env` / service_role  
- Scripts de login com password  
- Prints com dados pessoais desnecessários  
- Matriz CSV mestre C3 (não reescrever; só referenciar placar)

## Ordem de fecho A4

1. Peers FIXED_IN_REPO/PROD + evidência  
2. Crosscut A4  
3. HANDOFF DRAFT→FINAL  
4. C1 revisão pessoal  
5. C1 zip + SHA em `00-fleahub-zips/`
