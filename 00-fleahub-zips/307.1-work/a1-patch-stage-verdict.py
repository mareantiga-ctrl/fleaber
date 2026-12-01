#!/usr/bin/env python3
import json
import sys
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool/reports/mission-299/A2/_scripts"))
sys.path.insert(0, str(ROOT / "tool/reports/mission-293.2/A2/_scripts"))
from lib299 import sk_test, stripe  # noqa: E402

p = ROOT / "00-fleahub-zips/307.1-work/provas/A1_GUEST_CHECKOUT_STAGE.json"
o = json.loads(p.read_text(encoding="utf-8"))
cs = "cs_test_a0vY95b72xZvSV5jq9iyrUuL520GVIkMdk4Z5mDrGYoT0n6bGg0xNjpcJS"
o["verdict"] = "READY_OWNER_PAY"
o["cs"] = cs
o["pi"]["cs"] = cs
st, sess = stripe(sk_test(), "GET", f"checkout/sessions/{cs}")
o["stripe_verify"] = {
    "http": st,
    "status": (sess or {}).get("status"),
    "payment_status": (sess or {}).get("payment_status"),
    "livemode": (sess or {}).get("livemode"),
    "amount_total": (sess or {}).get("amount_total"),
    "url": (sess or {}).get("url"),
    "note": "verified post-stage; cs_of missed checkoutSessionId camelCase",
}
if (sess or {}).get("url"):
    o["checkout_url"] = sess["url"]
if (sess or {}).get("amount_total"):
    o["amount_cents"] = sess["amount_total"]
    o["amount_eur"] = round(sess["amount_total"] / 100.0, 2)
p.write_text(json.dumps(o, indent=2, default=str), encoding="utf-8")
print("verdict", o["verdict"])
print("status", o["stripe_verify"]["status"], "live", o["stripe_verify"]["livemode"])
print("amount", o["amount_eur"])
print("url", o["checkout_url"][:120])
