"""
Export all ticket fields from Freshdesk.

API: GET /api/v2/ticket_fields
Auth: Basic (API key as username, 'X' as password)
Output: output/freshdesk_ticket_fields.ndjson

Note: This endpoint returns all fields in a single response (no pagination).
Custom fields are included alongside default fields.
"""

import json
import sys

from config import ensure_output_dir, validate_freshdesk
from rate_limiter import freshdesk_get


def export() -> int:
    """Export all Freshdesk ticket fields. Returns count of exported records."""
    validate_freshdesk()
    out_path = ensure_output_dir() / "freshdesk_ticket_fields.ndjson"
    total = 0

    try:
        resp = freshdesk_get("/ticket_fields")
        fields = resp.json()
    except Exception as e:
        print(f"  Error fetching ticket fields: {e}", file=sys.stderr)
        return 0

    with open(out_path, "w") as f:
        for field in fields:
            f.write(json.dumps(field, default=str) + "\n")
            total += 1

    print(
        f"  Ticket fields complete: {total} records -> {out_path}",
        file=sys.stderr,
    )
    return total


if __name__ == "__main__":
    count = export()
    print(f"Exported {count} ticket fields")
