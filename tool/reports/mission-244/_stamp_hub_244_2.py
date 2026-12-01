#!/usr/bin/env python3
"""Stamp Hub index + version for mission 244.2 publish."""
from __future__ import annotations

import json
import re
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
SRC = ROOT / "build" / "web" / "index.html"
DST_DIR = ROOT / "deploy" / "fleaber_pt" / "fleahub"
DST = DST_DIR / "index.html"
STAMP = "244.2-hub-publish-20261112"
BOOT_V = "2442"
APK = "1.0.0+2048"


def main() -> int:
    text = SRC.read_text(encoding="utf-8")
    # Ensure base href
    if 'href="/fleahub/"' not in text and "href='/fleahub/'" not in text:
        text = re.sub(
            r'<base href="[^"]*"\s*/?>',
            '<base href="/fleahub/">',
            text,
            count=1,
        )
    text = re.sub(
        r"flutter_bootstrap\.js\?v=[^'\"]+",
        f"flutter_bootstrap.js?v={BOOT_V}",
        text,
    )
    meta = f'<meta name="fleaber-build" content="{STAMP}" />'
    if "fleaber-build" in text:
        text = re.sub(r'<meta name="fleaber-build"[^>]*>', meta, text)
    else:
        text = text.replace("</head>", f"  {meta}\n</head>")
    DST.parent.mkdir(parents=True, exist_ok=True)
    DST.write_text(text, encoding="utf-8", newline="\n")

    now = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    (DST_DIR / "FLEABER_BUILD_STAMP.txt").write_text(
        "\n".join(
            [
                f"STAMP={STAMP}",
                "NOTE=244.2-hub-publish;H01-H05;version-manifest-hubhtml-stripe-success;no-stripe-live",
                f"DATE={now}",
                f"APK={APK}",
                "BASELINE_ZIP=244.1",
                "",
            ]
        ),
        encoding="utf-8",
    )
    version = {
        "app_name": "fleaber",
        "version": "1.0.0",
        "build_number": "2048",
        "package_name": "fleaber",
        "hub_stamp": STAMP,
    }
    (DST_DIR / "version.json").write_text(
        json.dumps(version, indent=2) + "\n", encoding="utf-8"
    )
    manifest = {
        "name": "FleaHub — Fleaber",
        "short_name": "FleaHub",
        "start_url": "/fleahub/",
        "display": "standalone",
        "background_color": "#0B1215",
        "theme_color": "#007782",
        "lang": "pt-PT",
        "icons": [
            {
                "src": "icons/Icon-192.png",
                "sizes": "192x192",
                "type": "image/png",
            },
            {
                "src": "icons/Icon-512.png",
                "sizes": "512x512",
                "type": "image/png",
            },
        ],
    }
    (DST_DIR / "manifest.json").write_text(
        json.dumps(manifest, indent=2) + "\n", encoding="utf-8"
    )
    print(f"STAMP_OK {STAMP}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
