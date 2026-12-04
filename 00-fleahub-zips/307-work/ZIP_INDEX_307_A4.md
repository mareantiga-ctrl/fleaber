# ZIP index — Mission 307 (A4)

**Machine:** Windows DESKTOP-7V43EAE · **Repo:** `C:\Users\Casa\Desktop\Fleaber\fleaber` (confirmed)  
**Indexed at:** 2026-12-01 ~18:31 Europe/Lisbon · Agent A4  
**No secrets** in this file.

| ZIP | Bytes | mtime (Europe/Lisbon) | SHA256 |
|-----|------:|-----------------------|--------|
| `303-C3-AUDITORIA-C1-REPARACAO.zip` | 9337225 | 2026-12-01 08:46 | `A49CC5F6F82A9D6FC9A598E2EA65CE3D83DED2181CA87739B2E1E21D030E2F97` |
| `304-C1-REPARACAO-INTEGRAL-DEFEITOS-REGRESSOES-303.zip` | 75825243 | 2026-12-01 10:01 | `3E4DDA6B3B67E753240FBA58B4C1F6236E79DD7E8D9C0ADD6E4C1D7D0432BB50` |
| `305-CURSOR-AGENTS-BACKUP-TOTAL-2026-12-01.zip` | 102426621 | 2026-12-01 16:52 | `4941A77DC64D0AB767AC4C156FF614592CE0BAFA2E709BA819E9336E9CC3F923` |
| `306-MASTER-CONTROL-GROK-BUILD-AGENTES-INCIDENTE.zip` | 84264 | 2026-12-01 17:31 | `6B358EFF68DCD59083695B284259ED5B75A4FFB0AA9336A8B5C0B303F8311774` |

## Local extracts (A4)

- `00-fleahub-zips/307-work/a4-extract/303/` — full 303 docs + FINDINGS (19) + lista/painel (binaries provas skipped)
- `00-fleahub-zips/307-work/extract-304/` — shared 304 unpack (RELATORIO / PROVAS_P0 / HANDOFF_303_REF / code / migrations / apk)
- `00-fleahub-zips/307-work/a4-extract/306/` — Master Control incidente briefing

## Baseline artefacts seen in tree (not independent runtime PASS)

| Artefact | Observed | Note |
|----------|----------|------|
| Hub `deploy/fleaber_pt/version.json` | stamp `304-C1`, `fleaber_build=3040` | File present; live deploy not re-probed by A4 |
| APK prova 304 | `fleaber-3040-release.apk` SHA `CAAD8B15…D4E6` versionCode 3040 | In ZIP 304 + `tool/reports/mission-304/provas/` |
| `pubspec.yaml` | `1.0.0+3020` | **Contradiction** vs claimed APK 3040 — source versionCode not bumped in this checkout |
| Stripe | admin default `test` | NO-GO · TEST only |
| DPD comercial | OFF / qa default | Preserve |
| Checkout branch at A4 start | dirty; later observed `cursor/a2-reservations-logistics-ec44` | A4 worktree: `fleaber-a4-307` → `cursor/a4-crosscut-review-c303` |

## Google Drive Master Control

Prefer local ZIPs. Drive docs listed in mission brief were **not** fetched (may need owner). No content invented.
