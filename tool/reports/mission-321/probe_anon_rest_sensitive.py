#!/usr/bin/env python3
"""Probe sensitive reads as real anon via PostgREST (not SET ROLE as superuser)."""
from __future__ import annotations

import json
import os
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
ENV = ROOT / "tool" / "live_ops_production.env"
OUT = ROOT / "tool" / "reports" / "mission-321" / "provas" / "anon_rest_sensitive_321.json"
URL = "https://bpmpkzwnrbmuqnhgdscf.supabase.co"


def load_anon() -> str:
    for line in ENV.read_text(encoding="utf-8").splitlines():
        if line.strip().startswith("SUPABASE_ANON_KEY"):
            return line.split("=", 1)[1].strip().strip('"').strip("'")
    raise SystemExit("anon missing")


def get(path: str, key: str) -> tuple[int, str]:
    req = urllib.request.Request(
        URL + path,
        headers={
            "apikey": key,
            "Authorization": f"Bearer {key}",
            "Accept": "application/json",
        },
        method="GET",
    )
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return resp.status, resp.read().decode("utf-8", errors="replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", errors="replace")


def main() -> int:
    key = load_anon()
    if "fxdknzrqjenzqcvnwqqq" in key:
        raise SystemExit("TEST anon leaked")
    out = {"tests": []}
    for path, label in [
        ("/rest/v1/profiles?select=id,iban,phone&limit=3", "profiles_iban_phone"),
        ("/rest/v1/profiles?select=id&limit=3", "profiles_id_only"),
        (
            "/rest/v1/orders?select=id,delivery_phone&limit=3",
            "orders_delivery_phone",
        ),
        (
            "/rest/v1/hub_profiles_public?select=id,phone_verified&limit=3",
            "hub_profiles_public",
        ),
    ]:
        status, body = get(path, key)
        leaked = False
        try:
            data = json.loads(body) if body else []
            if isinstance(data, list):
                for row in data:
                    if isinstance(row, dict):
                        for k, v in row.items():
                            if k in ("iban", "phone", "delivery_phone") and v:
                                leaked = True
        except Exception:
            data = body[:300]
        out["tests"].append(
            {
                "label": label,
                "status": status,
                "leaked": leaked,
                "body_preview": data if not isinstance(data, str) else data,
            }
        )
    OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2)[:3500])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
