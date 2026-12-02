"""Apply A2-310.2 chat preview allowlist migration to PROD."""
from __future__ import annotations

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from a2_3102_investigate import connect_prod  # noqa: E402

MIG = (
    pathlib.Path(__file__).resolve().parents[5]
    / "supabase"
    / "migrations"
    / "20261202201000_a2_3102_chat_preview_hand_cancel_allowlist_batata.sql"
)


def main() -> int:
    sql = MIG.read_text(encoding="utf-8")
    conn, via = connect_prod()
    print(f"connected via {via}")
    with conn.cursor() as cur:
        cur.execute(sql)
        cur.execute(
            "select public.batata_chat_client_notes_allowed(%s),"
            " public.batata_chat_client_notes_allowed(%s),"
            " public.batata_chat_is_forged_inbox_preview(%s),"
            " public.batata_chat_is_forged_inbox_preview(%s)",
            (
                "Entrega em mão confirmada",
                "Reserva cancelada",
                "Entrega em mão confirmada",
                "Encomenda enviada",
            ),
        )
        row = cur.fetchone()
        print(
            {
                "allowed_hand": row[0],
                "allowed_cancel": row[1],
                "forged_hand": row[2],
                "forged_enviada": row[3],
            }
        )
    conn.close()
    print("OK migration applied")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
