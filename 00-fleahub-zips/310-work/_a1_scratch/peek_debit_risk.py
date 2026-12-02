import importlib.util
from pathlib import Path

p = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-293.2\A2\_scripts\cred_pg.py")
spec = importlib.util.spec_from_file_location("c", p)
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
conn = m.connect(read_only=True)
rows = m.q(
    conn,
    """
    SELECT prosrc FROM pg_proc WHERE proname = 'batata_wallet_payout_debit'
    """,
)
src = rows[0]["prosrc"] if rows else ""
for needle in (
    "risk_status",
    "under_review",
    "blocked",
    "held",
    "clear",
    "banned",
):
    print(needle, src.find(needle))
# print risk-related snippet
idx = src.find("risk_status")
print("---snippet---")
print(src[max(0, idx - 80) : idx + 220])
conn.close()
