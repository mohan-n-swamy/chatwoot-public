"""
Export all contacts from Freshdesk.

API: GET /api/v2/contacts?per_page=100&page=N
Auth: Basic (API key as username, 'X' as password)
Output: output/freshdesk_contacts.ndjson
"""

import json
import sys

from config import ensure_output_dir, validate_freshdesk
from rate_limiter import freshdesk_get

PER_PAGE = 100


def export() -> int:
    """Export all Freshdesk contacts. Returns count of exported records."""
    validate_freshdesk()
    out_path = ensure_output_dir() / "freshdesk_contacts.ndjson"
    total = 0
    page = 1

    with open(out_path, "w") as f:
        while True:
            try:
                resp = freshdesk_get("/contacts", params={"per_page": PER_PAGE, "page": page})
                contacts = resp.json()
            except Exception as e:
                print(f"  Error fetching contacts page {page}: {e}", file=sys.stderr)
                page += 1
                # Freshdesk returns 403 after page 40 for /contacts filter.
                # If we get an error on a page > 1 and had results, likely end.
                if total > 0:
                    break
                continue

            if not contacts:
                break

            for contact in contacts:
                f.write(json.dumps(contact, default=str) + "\n")

            total += len(contacts)
            print(f"  Exported {total} contacts (page {page})", file=sys.stderr)

            if len(contacts) < PER_PAGE:
                break
            page += 1

    print(f"  Contacts complete: {total} records -> {out_path}", file=sys.stderr)
    return total


if __name__ == "__main__":
    count = export()
    print(f"Exported {count} contacts")
