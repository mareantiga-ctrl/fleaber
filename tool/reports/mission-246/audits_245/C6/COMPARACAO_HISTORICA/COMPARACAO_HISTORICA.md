# Comparação histórica — pós-freeze (245 C6)

Escrito **depois** de `RELATORIO_CEGO_ORIGINAL.md`.

Fontes: `243-C6-redteam-cego-seguranca.zip`, `244-C1-correcao-achados-243.zip`, README (244.1/244.2), runtime 245.

## Fechos 243 → 244 → 245 reteste

| Achado 243 C6 | 244 claim | 245 runtime |
|---------------|-----------|-------------|
| F-019/020 P0 free DPD via hand modality | FIXED `94400` | **PASS** F-001/002 (`modality_method_mismatch`) |
| F-002 set_order_delivery_hand | FIXED `94400` | **PASS** F-005 |
| F-027 chat spoof | FIXED `94404` | **PASS** F-009 |
| F-024 guest revoke | não núcleo 244 | **FAIL** F-017 residual |
| F-006/F-085 GoTrue enum | não | **FAIL** F-006 histórica |
| F-026 seller delivery PATCH | não | **FAIL** F-011 residual |
| Connect/reconcile fechos 234 | — | **PASS** F-008/F-022 |

244 também: pickup quote FIXED → **PASS** F-019 (299¢); pairing anon FIXED → **PASS** F-021.

## Novidades 245 (não no núcleo 243/244)

| ID | Sev | Nota |
|----|-----|------|
| **C245-F-012** | P1 | `cancelado_reembolsado` (criado em **94410**/244.1) **sem** denylist reopen — efeito colateral da correção |
| **C245-F-013b** | P1 | home RPC pós-pago com snapshot null; hand foi endurecido em 94400, home/pickup assimétricos |
| **C245-F-003/004/020** | P2 | alias `ctt`/`correios` flat 350 + begin — fora do path DPD weight |
| **C245-F-007** | P2 | `fleaber://` allowlist permissiva (código) |

## Regressões

Nenhuma regressão dos P0 243 free-ship / chat spoof / pairing.  
**Nova superfície 94410** introduziu F-012 (status sem ACL reopen).

## Alinhamento veredicto

243 C6 e 244 C1: NO-GO.  
245 C6: **NO-GO** (P1 novos + P2 abertos), apesar dos fechos P0 de 243.
