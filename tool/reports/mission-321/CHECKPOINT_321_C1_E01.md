# Checkpoint — 321-C1-E01 (C1)

**UTC:** 2026-12-14T08:25:00Z (Europe/Lisbon ≈ same)  
**Branch tip:** `d3589630`  
**Hub:** `321-C1-E01` live on fleaber.pt/fleahub/ · build_number `3210`  
**APK:** `3210` SHA256 `7DE3B52A04934D7076B675770A457D877338E2829FD208871CF53FA67BF825E8`  
**Install:** TCL JRK7AINR9DIJEQ8P OK · Redmi a698f0de **offline** (pending Owner USB)  
**PROD:** bpmpkzwnrbmuqnhgdscf · Stripe TEST · DPD OFF · NO-GO

## FIXED_CODE / applied (não PASS FIRME sem prova Owner/C3)

| Cluster | IDs | Estado |
|---|---|---|
| Chat 1 card + preço negociado | OWN multi-card, stale-after-pay, Avaliar×2, header | FIXED_CODE |
| Morada Confirmar | LM-01088 | FIXED_CODE |
| Cookie + legal Hub | OWN cookie/legal footer/anon | FIXED_CODE |
| Heart favoritos Hub | OWN-MKT-HEART | FIXED_CODE (landing+perfil) |
| Gravado sold Reservar | OWN-GRAVADO-RESERVAR-SOLD | FIXED_CODE |
| Cancel inbox sort | LM-01600 | FIXED_CODE (retry allowlist) |
| Stripe expire unpaid | LM-00683+ · OWN stock-held | FIXED_CODE + Edge PROD |
| Filtros Marketplace Hub | LM-00806 / 00906 | FIXED_CODE |
| Search → PDP | OWN-SEARCH-CARD · LM-01183/01255 | FIXED_CODE + view product_id PROD |
| Diretos-web route | OWN-DIRETOS-WEB · LM-00985 | FIXED_CODE + apex bridge HTTP 200 |
| Auto-feedback cron | LM-01618 | FIXED_CODE + cron active PROD |

## Pendências (Owner / C3)

- Instalar APK 3210 no Redmi quando USB online
- Retestes UX/gestuais Owner-assist (chat cards, Stripe cancel, filtros, search PDP, heart)
- OWN ANUNCIOS-REFS-COM-ERROS (higiene vs estado — Master aberto)
- OWN HUB-NOVO-ANUNCIO-FOTO-GALERIA (web picker — reteste)
- OWN NOTIF-ENCOMENDAS-NO-NAV (routing code OK — reteste Hub)
- OWN CONJUNTO-RESERVAR-BELOW-FOLD (footer sticky presente — reteste)
- Sem PASS FIRME neste ZIP

## Provas autónomas

- Hub version.json stamp `321-C1-E01` · diretos-web:200 · Stripe bridges:200
- PROD view cols product_id/checkout_product_id
- PROD cron `batata-auto-feedback-48h` active `17 * * * *`
- Edge `create-payment-intent` deployed
- APK install log TCL
