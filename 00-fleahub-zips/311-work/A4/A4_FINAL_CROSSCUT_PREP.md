---
cursor:
  subagentId: "bc-a01257e2-750b-51c2-884a-e465cfb02fd2"
---

# A4 — final crosscut + ZIP reseal prep

**When:** 2026-12-04 Europe/Lisbon  
**Tip:** `dd3823b79730501beb75b332a9e8c308685a12a4`+  
**Bake window:** **OPEN** (C3 pause confirmed; A3 baking/installing/E2E)

## Standing order

1. **Wait** for A3 bake/install/E2E report (APK/Hub build ids + per-ID device results).  
2. Run **final A4 crosscut** (code tip vs claims vs device evidence; FIXED≠PASS; BATATA; no C3 CSV touch).  
3. **Do not reseal** until **C1 final review** green-lights.  
4. Then reseal `00-fleahub-zips/311-C1-UNIFICACAO-COMERCIAL-APP-HUB-E-CORRECOES-309.zip` → **new SHA-256** + update VERSION_MANIFEST / matriz / HANDOFF / `00-fleahub-zips/README.md`.

## Reseal checklist (when unlocked)

- [ ] Confirm tip still `dd3823b`+ (or document newer tip if A3 landed follow-ups)
- [ ] Pull A3 E2E verdicts into matriz states (device PASS / FAIL / SKIP)
- [ ] F-309-006 gesto or documented SKIP
- [ ] Copy #30 migs + #31 chat note into pack if missing from sealed tree
- [ ] Refresh HANDOFF_C3 from store → pack
- [ ] Refresh A4_MATRIZ / crosscut notes
- [ ] `Compress-Archive` / zip → SHA-256 → replace or next suffix per fleahub-zips rule (this is same pack name reseal — C1 decides overwrite vs `.N`)
- [ ] Update README pack table with new SHA
- [ ] Integrity note: NO-GO · ≠ C3 PASS · 927 intact

## Current parcial (do not claim final)

| Pack | SHA-256 |
|---|---|
| `311-C1-UNIFICACAO-COMERCIAL-APP-HUB-E-CORRECOES-309.zip` | `09AB79B922B1D0DC60522A0A61A4DEF2F75B5004BFF1F7C79492652A6A32EF25` |

## Docs already flipped to bake OPEN

- `docs/c1-311-matriz-implementacao.md`
- `docs/HANDOFF_C3.md`
- `00-fleahub-zips/311-work/VERSION_MANIFEST.md`
