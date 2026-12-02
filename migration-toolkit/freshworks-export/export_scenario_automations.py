"""
Export all scenario automations (macros) from Freshdesk.

API: GET /api/v2/scenario_automations?per_page=100&page=N
Auth: Basic (API key as username, 'X' as password)
Output: output/freshdesk_macros.ndjson
"""

import json
import sys

from config import ensure_output_dir, validate_freshdesk
from rate_limiter import freshdesk_get

PER_PAGE = 100


def export() -> int:
    """Export all Freshdesk scenario automations (macros). Returns count of exported records."""
    validate_freshdesk()
    out_path = ensure_output_dir() / "freshdesk_macros.ndjson"
    total = 0
    page = 1

    with open(out_path, "w") as f:
        while True:
            try:
                resp = freshdesk_get(
                    "/scenario_automations",
                    params={"per_page": PER_PAGE, "page": page},
                )
                macros = resp.json()
            except Exception as e:
                print(f"  Error fetching macros page {page}: {e}", file=sys.stderr)
                break

            if not macros:
                break

            for macro in macros:
                f.write(json.dumps(macro, default=str) + "\n")

            total += len(macros)
            print(f"  Exported {total} macros (page {page})", file=sys.stderr)

            if len(macros) < PER_PAGE:
                break
            page += 1

    print(f"  Macros complete: {total} records -> {out_path}", file=sys.stderr)
    return total


if __name__ == "__main__":
    count = export()
    print(f"Exported {count} scenario automations (macros)")
