# Comparação histórica — pós-freeze cego (Missão 243 C6)

**Ordem:** escrito **depois** de `RELATORIO_CEGO_ORIGINAL.md` (CP02).  
**Fontes:** ZIPs `220-C6`, `234-C6`, `239`, `240`, `241`, `242-C1`, README; paralelos `243-C3`, `243-C7` (não lidos na fase cega).

---

## 1. Estado das falhas 234-C6 / 220 após 242 (reteste 243)

| ID histórico | Sev | 234 status | 243 C6 runtime | Nota |
|--------------|-----|------------|----------------|------|
| C234-F-030 reconcile anon oracle | P1 | CONFIRMADO | **PASS** (F-001, HTTP 401) | Fechado pós-242/hardening |
| C234-F-013 Connect comprador | P2 | CONFIRMADO | **PASS** (F-007 `seller_only`) | Fechado |
| C234-F-020 payout comprador | P2 | CONFIRMADO | **PASS** (F-007) | Fechado |
| C218-F-084 withdrawal GUC | P2 | REGRESSÃO_ABERTA | **PASS** (F-011) | Fechado |
| C218-F-081 DPD get_label buyer | P2 | REGRESSÃO_ABERTA | **PASS** (F-008 403) | Fechado (antes `label_not_created`) |
| C218-F-082 auth-recover redirect | P2 | REGRESSÃO_ABERTA | **PASS** (F-029 allowlist código) | Fechado em Edge |
| C218-F-085 GoTrue recover enum | P3 | REGRESSÃO_ABERTA | **FAIL** (F-006) | **Ainda aberto** |

---

## 2. 239 / 240 / 241 → 242 e o que 243 C6 valida

| Tema | 239–241 | 242 fix | 243 C6 |
|------|---------|---------|--------|
| Hand vs `orders_dpd_service_chk` | P0 F-239-01 / F240-014 | mig 93300 NULL | Hand begin não retestado E2E Stripe; quote hand→0 OK; **novo** bypass DPD+hand modality |
| Bundle `total_eur` underpay | 241 P0 | mig 93400 | F-012 underprice catalog PASS; conjuntos C4 → ver 243-C3 (fora runtime C6) |
| Settle LIVE sticky | 241 P0 | Edge | Não retestado LIVE (regra) |
| Expire + `cs_` | 241 P0 | mig 93500 | NOT_TESTED destroy; código presente |
| Carrier portes 0 histórico | F240-002 P1 OPEN | sem mutate | **Nova causa explorável:** F-019/020 |
| `set_order_delivery_hand` | F240-010 P2 | 93300 reshaped | **Ainda FAIL** F-002 |

---

## 3. Novidade vs duplicação — achado P0 F-019/020

| Comparável | Relação | Diferença |
|------------|---------|-----------|
| F240-002 carrier pago portes 0 | **Sintoma de dados** | 240 inventariou histórico; **não** provou vetor `p_delivery.shipping_modality=hand` + método DPD |
| 234-C7 F-043/044 pickup €0 | Mitigado (C7 243) | Método `pickup`; nosso vetor é **method=DPD** + modality hand no JSON |
| 243-C7 F-243-01 pickup+PUDO | Ortogonal | C7: pickup não cotiza; C6: DPD cotiza **0** por spoof modality |
| 205 free_ship / portes override | Família histórica | Vetor concreto actual = early-return em `91200` via `p_delivery` |

**Classificação:** **NOVO (exploit path runtime P0)** que explica como portes DPD a 0€ ainda podem ser **criados** após 242, apesar do fix hand/CHECK e da mitigação pickup€0.

Prova distintiva 243: order `9554629d-…` com `shipping_method=Envio Transportadora (DPD)`, `shipping_modality=shop_to_shop`, `shipping_cents_charged=0`, attempt `shipping_cents=0`.

---

## 4. Paralelos 243 (outros auditores)

| ZIP | Foco | Overlap com C6 |
|-----|------|----------------|
| 243-C3 | Integral; P0 conjuntos C4 | Não retestado aqui; C6 não contradiz NO-GO |
| 243-C7 | Comercial; P1 pickup quote | Ortogonal; ambos NO-GO; C7 não listou F-019 |
| 243-C8 | Arquitectura expire/zombie | Fora do núcleo ACL C6 |

---

## 5. Síntese

- **Fechos reais pós-234:** oracle reconcile, Connect/payout buyer, DPD label ACL, withdrawal, auth-recover redirect.  
- **Regressão aberta 220:** GoTrue enum (F-006).  
- **Residual 240:** set_order_delivery_hand (F-002); PII delivery seller PATCH (F-026, afinidade F240-010).  
- **Novo P0 segurança/comercial:** quote/begin free-ship DPD via `p_delivery` hand (F-019/020).  
- Veredicto alinhado com 242/243-C3/C7: **NO-GO**.
