"""
Export all groups from Freshdesk.

API: GET /api/v2/groups?per_page=100&page=N
Auth: Basic (API key as username, 'X' as password)
Output: output/freshdesk_groups.ndjson
"""

import json
import sys

from config import ensure_output_dir, validate_freshdesk
from rate_limiter import freshdesk_get

PER_PAGE = 100


def export() -> int:
    """Export all Freshdesk groups. Returns count of exported records."""
    validate_freshdesk()
    out_path = ensure_output_dir() / "freshdesk_groups.ndjson"
    total = 0
    page = 1

    with open(out_path, "w") as f:
        while True:
            try:
                resp = freshdesk_get("/groups", params={"per_page": PER_PAGE, "page": page})
                groups = resp.json()
            except Exception as e:
                print(f"  Error fetching groups page {page}: {e}", file=sys.stderr)
                break

            if not groups:
                break

            for group in groups:
                f.write(json.dumps(group, default=str) + "\n")

            total += len(groups)
            print(f"  Exported {total} groups (page {page})", file=sys.stderr)

            if len(groups) < PER_PAGE:
                break
            page += 1

    print(f"  Groups complete: {total} records -> {out_path}", file=sys.stderr)
    return total


if __name__ == "__main__":
    count = export()
    print(f"Exported {count} groups")
