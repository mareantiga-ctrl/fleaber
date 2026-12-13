# Owner Gmail → 25 listing photos (PROD)

**Project:** `bpmpkzwnrbmuqnhgdscf` only  
**Never:** `fxdknzrqjenzqcvnwqqq` (TEST)

## What

- Schema: `profiles.max_listing_photos` (migration `20261213194500_owner_max_listing_photos_batata.sql`)
- Client: `SellerProductFormWidget` (App + Hub share this route) reads the column; default stays **10**
- Data: set Owner open real Gmail accounts to **25**

## Apply on Windows (CredMan)

```powershell
cd C:\Users\Casa\Desktop\Fleaber\fleaber
# discover only
python tool/reports/mission-owner-25-photos/apply_owner_gmail_25_photos_prod.py --dry-run
# apply migration + UPDATE
python tool/reports/mission-owner-25-photos/apply_owner_gmail_25_photos_prod.py
```

CredMan target: `FleaberProdPostgres` → pooler user `postgres.bpmpkzwnrbmuqnhgdscf`.

## Bake

Code change is required for the cap to take effect → **Hub + APK bake** after merge. DB-only is not enough (client still hard-defaults to 10 until new build).
