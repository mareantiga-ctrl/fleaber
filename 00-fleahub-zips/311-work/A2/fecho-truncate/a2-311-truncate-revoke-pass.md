---
cursor:
  subagentId: "bc-759208f3-b732-5747-a4bf-789e266e2d16"
---

# A2 Mission 311 — TRUNCATE revoke PASS

**When:** 2026-12-06 ~10:28 UTC (Europe/Lisbon winter = same clock)  
**PROD:** `bpmpkzwnrbmuqnhgdscf` · **TEST not touched**  
**Stripe TEST · NO-GO · no APK**

## Verdict

**FIXED_IN_PROD** for FSA-51 / C3 TRUNCATE anon on `user_blocks` + `user_reports`.

## What landed

- Migration: `supabase/migrations/20261206103000_a2_311_revoke_anon_truncate_user_moderation_batata.sql`
- Also revoked related `TRIGGER` + `REFERENCES` from `anon`/`authenticated`
- Kept intentional authenticated DML; `service_role` ALL

## Proof (absolute paths)

- `C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-311\A2\provas\A2_311_TRUNCATE_GRANTS_BASELINE.json`
- `C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-311\A2\provas\A2_311_TRUNCATE_REVOKE_POST_APPLY.json`
- `C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-311\A2\provas\A2_311_TRUNCATE_DENIED_PROOF.json` (anon/auth → SQLSTATE 42501)
- Report: `C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-311\A2\A2_311_TRUNCATE_REVOKE_REPORT.md`
- ZIP: `C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\311-A2-TRUNCATE-REVOKE.zip`
- SHA256: `845735C0559FBC6646812D8FC5D120F0FEE8DC3662BEBA914672F8DBBDA9F954`

## Branch / PR

- Branch: `cursor/a2-311-revoke-anon-truncate-2d16`
- PR: (filled after open)

## Notes for A4

Fold A2 ZIP into cumulative `311-C1-E01`. A2 does not claim C3 PASS — FIXED_IN_PROD only.
