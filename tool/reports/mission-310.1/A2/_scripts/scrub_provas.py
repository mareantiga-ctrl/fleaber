import json
import re
from pathlib import Path

pat = re.compile(r"\b(re_|pi_|cs_test_|evt_)([A-Za-z0-9]{8,})")


def scrub(obj):
    if isinstance(obj, dict):
        return {k: scrub(v) for k, v in obj.items()}
    if isinstance(obj, list):
        return [scrub(x) for x in obj]
    if isinstance(obj, str):
        if "…" in obj and len(obj) <= 24:
            return obj
        return pat.sub(lambda m: m.group(1) + m.group(2)[:8] + "…", obj)
    return obj


bases = [
    Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\310.1-work\A2\provas"),
    Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-310.1\A2\provas"),
]
for base in bases:
    for p in base.glob("*.json"):
        data = json.loads(p.read_text(encoding="utf-8"))
        p.write_text(json.dumps(scrub(data), indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print("scrubbed", p)

base = bases[0]
for f in base.glob("*.json"):
    t = f.read_text(encoding="utf-8")
    bad = []
    if re.search(r"sk_(test|live)_[A-Za-z0-9]{10,}", t):
        bad.append("full_sk")
    if re.search(r"re_[A-Za-z0-9]{20,}", t):
        bad.append("full_re")
    if re.search(r"pi_[A-Za-z0-9]{20,}", t):
        bad.append("full_pi")
    print(f.name, "BAD" if bad else "CLEAN", ",".join(bad))
