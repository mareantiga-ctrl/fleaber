#!/usr/bin/env python3
"""Patch /etc/caddy/Caddyfile: sensitiveProbe 404 + /version handle."""
from __future__ import annotations

from pathlib import Path

SRC = Path("/etc/caddy/Caddyfile")
OUT = Path("/tmp/Caddyfile.321.patch")


def main() -> int:
    text = SRC.read_text(encoding="utf-8")
    marker = "\t# Mission 270 — real ops/meta (must not SPA-mask)\n"
    insert = (
        "\t# LM-01531 / 01388 / 01409 — never SPA soft-200 for probe paths\n"
        "\t@sensitiveProbe {\n"
        "\t\tpath /.env /.env.* /.git /.git/* /Caddyfile /.htaccess "
        "/wp-config.php /composer.json /package.json\n"
        "\t}\n"
        "\thandle @sensitiveProbe {\n"
        '\t\trespond "Not Found" 404\n'
        "\t}\n"
        "\n"
    )
    if "sensitiveProbe" not in text:
        if marker not in text:
            raise SystemExit("MARKER_MISSING")
        text = text.replace(marker, insert + marker, 1)

    ver = (
        "\thandle /version.json {\n"
        "\t\theader Content-Type application/json\n"
        "\t\tfile_server\n"
        "\t}\n"
    )
    ver_new = (
        "\thandle /version.json {\n"
        "\t\theader Content-Type application/json\n"
        "\t\tfile_server\n"
        "\t}\n"
        "\t# LM-01421 — /version must not SPA soft-404\n"
        "\thandle /version {\n"
        "\t\theader Content-Type application/json\n"
        "\t\trewrite * /version.json\n"
        "\t\tfile_server\n"
        "\t}\n"
    )
    if "handle /version {" not in text and ver in text:
        text = text.replace(ver, ver_new, 1)

    OUT.write_text(text, encoding="utf-8")
    print("patched_bytes", len(text))
    print("has_sensitive", "sensitiveProbe" in text)
    print("has_version_handle", "handle /version {" in text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
