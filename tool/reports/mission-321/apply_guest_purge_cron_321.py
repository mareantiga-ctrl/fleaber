#!/usr/bin/env python3
"""Apply LM-00699 guest purge cron on PROD; prove counts."""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect  # noqa: E402


def main() -> int:
    conn, where = connect()
    out: dict = {"where": where}
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                select count(*) from public.commerce_guest_sessions
                where revoked_at is null and expires_at < timezone('utc', now())
                """
            )
            out["expired_before"] = cur.fetchone()[0]

            cur.execute(
                """
                do $$
                begin
                  if exists (
                    select 1 from cron.job where jobname = 'batata-guest-sessions-purge'
                  ) then
                    perform cron.unschedule('batata-guest-sessions-purge');
                  end if;
                  perform cron.schedule(
                    'batata-guest-sessions-purge',
                    '23 * * * *',
                    $cron$select public.batata_commerce_guest_sessions_purge_expired(2000);$cron$
                  );
                end $$;
                """
            )

            cur.execute(
                "select public.batata_commerce_guest_sessions_purge_expired(5000)"
            )
            out["purge_result"] = cur.fetchone()[0]

            cur.execute(
                """
                select jobname, schedule, active
                from cron.job
                where jobname = 'batata-guest-sessions-purge'
                """
            )
            row = cur.fetchone()
            out["cron"] = (
                {"name": row[0], "schedule": row[1], "active": row[2]}
                if row
                else None
            )

            cur.execute(
                """
                select count(*) from public.commerce_guest_sessions
                where revoked_at is null and expires_at < timezone('utc', now())
                """
            )
            out["expired_after"] = cur.fetchone()[0]

            cur.execute(
                """
                select jobname, schedule, active
                from cron.job
                where jobname = 'batata-auto-feedback-48h'
                """
            )
            fb = cur.fetchone()
            out["auto_feedback_cron"] = (
                {"name": fb[0], "schedule": fb[1], "active": fb[2]}
                if fb
                else None
            )
    finally:
        conn.close()

    dest = ROOT / "tool/reports/mission-321/provas/guest_purge_cron_321.json"
    dest.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, default=str))
    ok = bool(out.get("cron") and out["cron"].get("active") and out.get("expired_after") == 0)
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
