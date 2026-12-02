"""
Export open+pending Freshdesk tickets updated in the last N days (K-D002: 60d).

API: GET /api/v2/tickets?updated_since=...&order_by=updated_at&order_type=asc
     &include=description&per_page=100&page=N
Auth: Basic (API key as username, 'X' as password)
Output: output/freshdesk_open_tickets.ndjson

Freshdesk caps list pagination at page 300 (30K records per sweep) and cannot
filter status server-side, so this walks an updated_since cursor across ALL
tickets in the window (~230K as of 2026-07-21 probe) and keeps status 2 (open)
and 3 (pending) client-side (~36K expected). Dedup by ticket id across cursor
boundaries.
"""

import json
import sys
from datetime import datetime, timedelta, timezone

from config import ensure_output_dir, validate_freshdesk
from rate_limiter import freshdesk_get

PER_PAGE = 100
PAGE_CAP = 300  # Freshdesk hard limit on list pagination
WINDOW_DAYS = 60
KEEP_STATUSES = {2, 3}  # open, pending


def export(window_days: int = WINDOW_DAYS) -> int:
    """Export open+pending tickets updated in the window. Returns kept count."""
    validate_freshdesk()
    out_path = ensure_output_dir() / "freshdesk_open_tickets.ndjson"
    cursor = (datetime.now(timezone.utc) - timedelta(days=window_days)).strftime(
        "%Y-%m-%dT%H:%M:%SZ"
    )
    seen: set[int] = set()
    scanned = 0
    kept = 0

    with open(out_path, "w") as f:
        while True:
            page = 1
            last_updated = None
            while page <= PAGE_CAP:
                resp = freshdesk_get(
                    "/tickets",
                    params={
                        "updated_since": cursor,
                        "order_by": "updated_at",
                        "order_type": "asc",
                        "include": "description",
                        "per_page": PER_PAGE,
                        "page": page,
                    },
                )
                tickets = resp.json()
                if not tickets:
                    break

                for t in tickets:
                    scanned += 1
                    last_updated = t.get("updated_at") or last_updated
                    if t["id"] in seen:
                        continue
                    seen.add(t["id"])
                    if t.get("status") in KEEP_STATUSES:
                        f.write(json.dumps(t, default=str) + "\n")
                        kept += 1

                if scanned % 5000 < PER_PAGE:
                    print(
                        f"  scanned {scanned}, kept {kept} (cursor {cursor}, page {page})",
                        file=sys.stderr,
                    )

                if len(tickets) < PER_PAGE:
                    # true end of window
                    print(
                        f"  Tickets complete: scanned {scanned}, kept {kept} -> {out_path}",
                        file=sys.stderr,
                    )
                    return kept
                page += 1

            if last_updated is None:
                break  # empty sweep — done
            # page cap hit: advance cursor to last seen updated_at and re-sweep
            cursor = last_updated
            print(f"  page cap hit, cursor advanced to {cursor}", file=sys.stderr)

    print(
        f"  Tickets complete: scanned {scanned}, kept {kept} -> {out_path}",
        file=sys.stderr,
    )
    return kept


if __name__ == "__main__":
    days = int(sys.argv[1]) if len(sys.argv) > 1 else WINDOW_DAYS
    count = export(days)
    print(f"Exported {count} open+pending tickets (last {days}d)")
