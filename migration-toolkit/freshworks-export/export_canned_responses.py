"""
Export all canned responses from Freshdesk.

API: GET /api/v2/canned_responses?per_page=100&page=N
Auth: Basic (API key as username, 'X' as password)
Output: output/freshdesk_canned_responses.ndjson

Note: Freshdesk canned responses may include folder-based organization.
We export the flat list; folder structure is preserved in each record's folder_id.
"""

import json
import sys

from config import ensure_output_dir, validate_freshdesk
from rate_limiter import freshdesk_get

PER_PAGE = 100


def export() -> int:
    """Export all Freshdesk canned responses. Returns count of exported records."""
    validate_freshdesk()
    out_path = ensure_output_dir() / "freshdesk_canned_responses.ndjson"
    total = 0
    page = 1

    with open(out_path, "w") as f:
        while True:
            try:
                resp = freshdesk_get(
                    "/canned_responses",
                    params={"per_page": PER_PAGE, "page": page},
                )
                items = resp.json()
            except Exception as e:
                print(
                    f"  Error fetching canned responses page {page}: {e}",
                    file=sys.stderr,
                )
                break

            if not items:
                break

            for item in items:
                f.write(json.dumps(item, default=str) + "\n")

            total += len(items)
            print(
                f"  Exported {total} canned responses (page {page})",
                file=sys.stderr,
            )

            if len(items) < PER_PAGE:
                break
            page += 1

    print(
        f"  Canned responses complete: {total} records -> {out_path}",
        file=sys.stderr,
    )
    return total


if __name__ == "__main__":
    count = export()
    print(f"Exported {count} canned responses")
