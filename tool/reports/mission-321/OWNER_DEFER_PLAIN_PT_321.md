# Lista Owner — português simples (39 + 2)

**Tip bake:** `43b19f09` · **open_c1=0** · **goal_complete=false** · **Sem C3** até ack Owner.  
**Fonte:** `OWNER_DEFER_LIST_321.md` · Europe/Lisbon 2026-12-14 ~14:10

Cada item: o que está mal · porque o C1 não resolve · o que o Owner decide/faz.

---

## A) Stripe TEST — cancelar → expirar → voltar a pagar (3)

### LM-00683 · LM-00684 · LM-00719
- **Mal:** Ainda não se viu contigo o ciclo completo: cancelar pagamento de teste → deixar expirar → retomar.
- **C1 não:** Precisa de gestos reais no Stripe e no telemóvel.
- **Tu:** Correr esse ciclo no Stripe TEST e dizer PASS/FAIL, ou adiar.

---

## B) DPD / portes / transportadora — desligado de propósito (13)

### LM-00706 · LM-00748 · LM-01056 · LM-01090 · LM-01112 · LM-01119 · LM-01205 · LM-01240 · LM-01332 · LM-01397 · LM-01398 · LM-01404 · LM-01538
- **Mal:** Etiquetas DPD / portes / transportadora estão **OFF** (NO-GO).
- **C1 não:** Ligar agora podia criar portes/etiquetas a sério.
- **Tu:** Manter OFF até ao lançamento, **ou** dizer «podes ligar DPD» num dia concreto.

---

## C) Encomendas antigas com dinheiro «estranho» (8)

### LM-01221 · LM-01324 · LM-01351 · LM-01361 · LM-01369 · LM-01537 · LM-01541 · LM-01563
- **Mal:** Encomendas velhas dizem «pago» mas falta rasto Stripe limpo.
- **C1 não:** Proibido mexer sozinho em dinheiro histórico (pode estragar a conta).
- **Tu:** Por cada uma: deixar como legado, curar à mão, ou autorizar um script Owner-assist.

---

## D) Plataforma / PC / rede / disco (13)

| ID | Mal | Porque C1 não | O que tu decides |
|---|---|---|---|
| **LM-01162** | Staging ≠ PROD de propósito | Não unifica bases sem ordem | Aceitar drift **ou** planear reforma do TEST |
| **LM-01225** | Lista de migrações pouco visível no pooler | Limite do acesso BD | Ops BD: expor tracking |
| **LM-01228** | Ficheiro mig local 20261112 desalinhado | Pareado com 01225 | Alinhar migração ou aceitar |
| **LM-01349** | Rotação de passwords/chaves a meio | C1 não roda secrets sozinho | Terminar rotação no CredMan |
| **LM-01360** | Automações prazo/peso/deltas OFF | Flags de negócio | Ligar **ou** manter OFF |
| **LM-01371** | Cron/Edge corta aos ~5s | Limite da plataforma | Subir timeout na Supabase **ou** aceitar |
| **LM-01381** | Chave anon JWT longa (normal no SDK) | Não é bug de app | Aceitar **ou** mudar política de chaves |
| **LM-01386** | Muitos APKs QA a ocupar disco | Higiene do PC | Apagar velhos / dizer o que guardar |
| **LM-01396** | Host BD directo só IPv6 nesta rede | Rede/ISP | VPN/IPv4 **ou** usar só pooler |
| **LM-01517** | `pg_net` com permissões PUBLIC; só admin revoga | Conta postgres não chega | Pedir revogação a Supabase/admin |
| **LM-01532** | Settings Auth públicos (SDK precisa) | Não é falha de app | Aceitar **ou** restringir com plano |
| **LM-01544** | Metadados Auth (igual ideia ao 01532) | Pareado | Idem 01532 |
| **LM-01561** | Secrets em texto no PC (não no git PROD) | Higiene local | Limpar ficheiros / só CredMan |

---

## E) iOS / Apple (2)

### LM-01529 · LM-01565
- **Mal:** Falta o **Team ID** Apple para deep links (AASA).
- **C1 não:** Só quem tem a conta Apple sabe/dá o TEAMID.
- **Tu:** Dar o Team ID / associar AASA antes do iOS, **ou** adiar iOS.

---

## F) Retestes teus — não estão «partidos» (2)

### LM-00656 — Compra «em mão» (já foi PASS noutro sítio)
### LM-00894 — Compra avulsa Stripe TEST (já foi PASS noutro sítio)
- **Mal:** Nada de código novo a partir; falta **revalidar** no telemóvel para carimbar PASS FIRME.
- **C1 não:** PASS FIRME só Owner/C3.
- **Tu:** Repetir o teste e confirmar PASS, **ou** pedir C3 **depois** do teu ack.

---

## Resumo

- **39** = decisões tuas (não trabalho C1 agora).
- **2** = tu repetires testes para carimbar PASS FIRME.
- Sem C3 até ack. `goal_complete=false`.
