#!/usr/bin/env python3
"""Upload hub.html + stripe-success to site root (parent of fleahub)."""
from __future__ import annotations

import ftplib
import ssl
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2].parent
# tool/reports/mission-244 -> tool -> repo
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
ENV_PATH = ROOT / "tool" / "fleahub_ftp.local.env"
HUB_HTML = ROOT / "website" / "hub.html"
STRIPE = ROOT / "deploy" / "fleaber_pt" / "stripe-success" / "index.html"


def load_env(path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        out[k.strip()] = v.strip()
    return out


def connect(cfg: dict[str, str]) -> ftplib.FTP:
    proto = (cfg.get("FTP_PROTOCOL") or "ftp").lower()
    host = cfg["FTP_HOST"]
    user = cfg["FTP_USER"]
    password = cfg["FTP_PASSWORD"]
    port = int(cfg.get("FTP_PORT") or 21)
    if proto == "ftps":
        ctx = ssl.create_default_context()
        ftp: ftplib.FTP = ftplib.FTP_TLS(context=ctx)
        ftp.connect(host, port, timeout=90)
        ftp.login(user, password)
        ftp.prot_p()
    else:
        ftp = ftplib.FTP()
        ftp.connect(host, port, timeout=90)
        ftp.login(user, password)
    ftp.set_pasv(True)
    return ftp


def ensure_dir(ftp: ftplib.FTP, name: str) -> None:
    try:
        ftp.cwd(name)
    except ftplib.error_perm:
        ftp.mkd(name)
        ftp.cwd(name)


def main() -> int:
    if not HUB_HTML.is_file():
        print("missing", HUB_HTML)
        return 1
    if not STRIPE.is_file():
        print("missing", STRIPE)
        return 1
    cfg = load_env(ENV_PATH)
    ftp = connect(cfg)
    # fleahub remote is typically /www/fleahub → site root /www
    remote_hub = (cfg.get("FTP_REMOTE_DIR") or "/www/fleahub").rstrip("/")
    site_root = remote_hub.rsplit("/", 1)[0] if "/" in remote_hub else "/www"
    print("site_root", site_root)
    ftp.cwd(site_root)
    # backup remote hub.html if present
    try:
        buf: list[bytes] = []
        ftp.retrbinary("RETR hub.html", buf.append)
        bak = ROOT / "tool" / "reports" / "mission-244" / "provas" / "hub.html.pre244_2.bak"
        bak.write_bytes(b"".join(buf))
        print("backed up remote hub.html ->", bak)
    except Exception as e:
        print("no remote hub.html backup:", e)
    with HUB_HTML.open("rb") as f:
        ftp.storbinary("STOR hub.html", f)
    print("uploaded hub.html", HUB_HTML.stat().st_size)
    # stripe-success/
    ensure_dir(ftp, "stripe-success")
    with STRIPE.open("rb") as f:
        ftp.storbinary("STOR index.html", f)
    print("uploaded stripe-success/index.html", STRIPE.stat().st_size)
    ftp.cwd("..")
    ftp.quit()
    print("EXTRAS_OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
