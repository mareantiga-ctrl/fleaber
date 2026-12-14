#!/usr/bin/env python3
"""Apply lives RLS tighten + anonymize email scrub; re-probe."""
from __future__ import annotations

import json
import sys
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
MIGS = [
    ROOT
    / "supabase/migrations/20261214130000_c1_321_lives_anon_feed_tighten_batata.sql",
    ROOT
    / "supabase/migrations/20261214131000_c1_321_anonymize_scrub_auth_email_batata.sql",
]
OUT = ROOT / "tool/reports/mission-321/provas/lives_anonymize_apply_321.json"


def main() -> int:
    conn, where = connect()
    out = {"where": where, "ts": datetime.now(timezone.utc).isoformat(), "steps": []}
    with conn.cursor() as cur:
        for m in MIGS:
            cur.execute(m.read_text(encoding="utf-8"))
            out["steps"].append(f"applied {m.name}")
        conn.commit()

        # Heal count
        cur.execute(
            """
            select count(*)::int
            from auth.users u
            join public.profiles p on p.id = u.id
            where p.anonymized_at is not null
              and coalesce(u.email,'') ilike '%@anonymized.fleaber.invalid'
            """
        )
        out["anonymized_with_scrubbed_email"] = cur.fetchone()[0]
        cur.execute(
            """
            select count(*)::int
            from auth.users u
            join public.profiles p on p.id = u.id
            where p.anonymized_at is not null
              and coalesce(u.email,'') not ilike '%@anonymized.fleaber.invalid'
              and coalesce(u.email,'') not ilike 'deleted+%'
            """
        )
        out["anonymized_still_real_email"] = cur.fetchone()[0]

        cur.execute(
            """
            select pg_get_expr(polqual, polrelid)
            from pg_policy
            where polrelid='public.lives'::regclass
              and polname='lives_select_feed_or_owner'
            """
        )
        out["lives_policy_qual"] = cur.fetchone()[0]

    conn.close()

    env = ROOT / "tool/live_ops_production.env"
    anon = None
    for line in env.read_text(encoding="utf-8").splitlines():
        if line.strip().startswith("SUPABASE_ANON_KEY"):
            anon = line.split("=", 1)[1].strip().strip('"').strip("'")
            break
    base = "https://bpmpkzwnrbmuqnhgdscf.supabase.co"

    def get(path: str):
        req = urllib.request.Request(
            base + path,
            headers={
                "apikey": anon,
                "Authorization": f"Bearer {anon}",
                "Accept": "application/json",
                "Prefer": "count=exact",
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                body = json.loads(resp.read().decode())
                return {
                    "status": resp.status,
                    "n": len(body) if isinstance(body, list) else None,
                    "content_range": resp.headers.get("content-range"),
                    "sample": body[:2] if isinstance(body, list) else body,
                }
        except urllib.error.HTTPError as e:
            b = e.read().decode("utf-8", errors="replace")
            try:
                jb = json.loads(b)
            except Exception:
                jb = b[:300]
            return {"status": e.code, "body": jb}

    out["rest"] = {
        "anon_lives_all": get("/rest/v1/lives?select=id,status,is_active&limit=50"),
        "anon_lives_ended": get(
            "/rest/v1/lives?select=id&status=eq.ended&limit=50"
        ),
        "anon_lives_live": get(
            "/rest/v1/lives?select=id&status=eq.live&is_active=eq.true&limit=20"
        ),
        "hub_lives_public": get(
            "/rest/v1/hub_lives_public?select=id,status&limit=5"
        ),
        "anon_stream_key": get("/rest/v1/lives?select=id,stream_key&limit=3"),
    }
    OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, default=str)[:5500])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
