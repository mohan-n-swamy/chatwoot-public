"""
Export all tags from Freshdesk.

API: GET /api/v2/admin/tags (admin endpoint, requires admin API key)
     Fallback: paginate through tickets and collect unique tags.
Auth: Basic (API key as username, 'X' as password)
Output: output/freshdesk_tags.ndjson

Note: Freshdesk doesn't have a clean public tags list endpoint.
The admin endpoint /api/v2/admin/tags works on some plans.
If that fails, we fall back to searching tickets to collect tags.
"""

import json
import sys

from config import ensure_output_dir, validate_freshdesk
from rate_limiter import freshdesk_get


def _try_admin_tags() -> list[dict] | None:
    """Try the admin tags endpoint. Returns list or None if unavailable."""
    try:
        resp = freshdesk_get("/admin/tags")
        tags = resp.json()
        if isinstance(tags, list):
            return tags
    except Exception:
        pass
    return None


def _collect_tags_from_tickets() -> list[dict]:
    """
    Fallback: scan recent tickets to collect unique tags.
    This won't get ALL tags but captures actively-used ones.
    """
    seen_tags: set[str] = set()
    page = 1
    max_pages = 20  # Scan up to 2000 tickets

    while page <= max_pages:
        try:
            resp = freshdesk_get(
                "/tickets",
                params={
                    "per_page": 100,
                    "page": page,
                    "include": "tags",
                    "order_by": "updated_at",
                    "order_type": "desc",
                },
            )
            tickets = resp.json()
        except Exception as e:
            print(f"  Error scanning tickets page {page}: {e}", file=sys.stderr)
            break

        if not tickets:
            break

        for ticket in tickets:
            for tag in ticket.get("tags", []):
                seen_tags.add(tag)

        print(
            f"  Scanned {page * 100} tickets, found {len(seen_tags)} unique tags",
            file=sys.stderr,
        )

        if len(tickets) < 100:
            break
        page += 1

    return [{"name": tag} for tag in sorted(seen_tags)]


def export() -> int:
    """Export all Freshdesk tags. Returns count of exported records."""
    validate_freshdesk()
    out_path = ensure_output_dir() / "freshdesk_tags.ndjson"

    # Try admin endpoint first
    tags = _try_admin_tags()
    if tags is not None:
        print(f"  Got {len(tags)} tags from admin endpoint", file=sys.stderr)
    else:
        print(
            "  Admin tags endpoint unavailable, scanning tickets...",
            file=sys.stderr,
        )
        tags = _collect_tags_from_tickets()

    with open(out_path, "w") as f:
        for tag in tags:
            f.write(json.dumps(tag, default=str) + "\n")

    print(f"  Tags complete: {len(tags)} records -> {out_path}", file=sys.stderr)
    return len(tags)


if __name__ == "__main__":
    count = export()
    print(f"Exported {count} tags")
