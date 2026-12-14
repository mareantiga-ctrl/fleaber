# Owner decision queue — Mission 321 (pós Owner+Master decisions)

**Tip bake:** `43b19f09` · **docs:** (this commit) · **open_c1=0** · **goal_complete=false** · **No auto-C3**

Updated: 2026-12-14 ~14:55 Europe/Lisbon — see `OWNER_DECISIONS_321_POST.md`

Flags: Stripe TEST · **DPD OFF** · **NO-GO** · PROD only

---

## 1) Stripe TEST — OWNER_DEFER → Owner+C3 later (3)

| ID | Status |
|---|---|
| LM-00683 | **OWNER_DEFER** — retest cancel→expire→resume with Owner+C3 later |
| LM-00684 | idem |
| LM-00719 | idem |

---

## 2) DPD commercial — OFF / NO-GO until launch prep (13)

| IDs | Status |
|---|---|
| LM-00706, 00748, 01056, 01090, 01112, 01119, 01205, 01240, 01332, 01397, 01398, 01404, 01538 | **OWNER_DEFER / NO-GO** — keep commercial OFF; activate only at launch prep |

---

## 3) Finance orphans — leave data; purge pre-launch (8)

| IDs | Status |
|---|---|
| LM-01221, 01324, 01351, 01361, 01369, 01537, 01541, 01563 | **OWNER_DEFER** — leave as-is (TEST/legacy); **purge pre-launch**. No C1 heal. |

Finance **logic** defects already **FIXED_CODE** (IDS): underpay, settle mismatch, webhook ledger, commission protection_fee, quarantine enforce, tip live-key reject. Orphans = data only.

---

## 4) Platform / ops (13)

| ID | Decision / result |
|---|---|
| LM-01162 | **ACCEPT** — PROD only; TEST remains suspended |
| LM-01225 | **DOCUMENTED** — `supabase_migrations.schema_migrations` **not visible** on pooler; cannot regularize via C1 pooler (`mig_tracking_01225_01228_321.json`) |
| LM-01228 | **DOCUMENTED** — local `20261112*` files exist; PROD tracking not exposable on pooler (paired 01225) |
| LM-01349 | **WAIT pre-launch** — credential rotation (document only) |
| LM-01360 | **ACCEPT / OFF** — seller deadline/weight/delta automations stay OFF |
| LM-01371 | **ACCEPT** — cron 7d: 13281 succeeded, **0** fail/timeout; no real-ops compromise → no code fix (`owner_decision_platform_tech_321.json`) |
| LM-01381 | **ACCEPT** — long-lived publishable anon JWT (SDK-expected) |
| LM-01386 | **DONE ops** — deleted 96+ quarantine/zip-stage QA APKs (~13.4 GB); kept 3210 current + 3201 backup + mission a3-evidence (`apk_hygiene_01386_321.json`) |
| LM-01396 | **ACCEPT** — keep pooler |
| LM-01517 | **NEEDS supabase_admin** — REVOKE as postgres reports OK but ACL grantor remains `supabase_admin` (`=arwdDxtm/supabase_admin` still present; anon still privileged). Exact intervention below. |
| LM-01532 | **ACCEPT** — GoTrue `/auth/v1/settings` public with anon (SDK) |
| LM-01544 | **ACCEPT** — auth settings metadata (paired 01532) |
| LM-01561 | **WAIT pre-launch** — workstation plaintext secrets hygiene |

### LM-01517 — exact `supabase_admin` intervention

Run in Supabase Dashboard SQL (role **supabase_admin** / support), PROD `bpmpkzwnrbmuqnhgdscf`:

```sql
REVOKE ALL ON TABLE net.http_request_queue FROM PUBLIC;
REVOKE ALL ON TABLE net._http_response FROM PUBLIC;
-- then grant only roles that must enqueue HTTP (typically service_role / postgres):
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE net.http_request_queue TO postgres, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE net._http_response TO postgres, service_role;
```

Verify: `anon`/`authenticated` must **not** have SELECT/INSERT on `net.*`.

---

## 5) Apple / iOS — defer launch phase (2)

| ID | Status |
|---|---|
| LM-01529, LM-01565 | **OWNER_DEFER** — iOS / AASA TEAMID at iOS launch phase |

---

## 6) Assist retest — Owner+C3 later (2)

| ID | Status |
|---|---|
| LM-00656 | **owner_assist_retest** — with Owner+C3 later |
| LM-00894 | **owner_assist_retest** — with Owner+C3 later |

---

## Counts (honest)

| Bucket | N |
|---|---:|
| open_c1 (executable) | **0** |
| owner_defer / launch / wait | **39** (decisions applied; not C1 code backlog) |
| owner_assist_retest | **2** |
| ops done this round | LM-01386 APK hygiene; LM-01517 documented admin SQL; LM-01371 investigated |

## Explicit non-actions

- **No auto-C3**
- No Hub/APK rebake (no app/code product change this round)
- No DPD ON · No finance orphan heal · No Stripe TEST cycle without Owner
