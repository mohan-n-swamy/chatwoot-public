"""
Export all users from Freshchat.

API: GET /v2/users (paginated via page/items_per_page or Link header)
Auth: Bearer token
Output: output/freshchat_users.ndjson

Freshchat v2 API uses cursor-based pagination via Link header or
page-based pagination depending on endpoint version. We handle both.
"""

import json
import sys

from config import ensure_output_dir, validate_freshchat
from rate_limiter import freshchat_get

PER_PAGE = 100


def _parse_next_link(link_header: str | None) -> str | None:
    """Parse the 'next' URL from a Link header, if present."""
    if not link_header:
        return None
    for part in link_header.split(","):
        if 'rel="next"' in part:
            url = part.split(";")[0].strip().strip("<>")
            return url
    return None


def export() -> int:
    """Export all Freshchat users. Returns count of exported records."""
    validate_freshchat()
    out_path = ensure_output_dir() / "freshchat_users.ndjson"
    total = 0
    page = 1

    with open(out_path, "w") as f:
        while True:
            try:
                resp = freshchat_get(
                    "/v2/users",
                    params={"items_per_page": PER_PAGE, "page": page},
                )
                data = resp.json()
            except Exception as e:
                print(
                    f"  Error fetching Freshchat users page {page}: {e}",
                    file=sys.stderr,
                )
                break

            # Freshchat may wrap users in a "users" key or return a list
            users = data.get("users", data) if isinstance(data, dict) else data
            if not users:
                break

            if not isinstance(users, list):
                print(
                    f"  Unexpected response format on page {page}: {type(users)}",
                    file=sys.stderr,
                )
                break

            for user in users:
                f.write(json.dumps(user, default=str) + "\n")

            total += len(users)
            print(
                f"  Exported {total} Freshchat users (page {page})",
                file=sys.stderr,
            )

            # Check for next page via Link header or result count
            next_url = _parse_next_link(resp.headers.get("Link"))
            if next_url:
                page += 1
            elif len(users) < PER_PAGE:
                break
            else:
                page += 1

    print(
        f"  Freshchat users complete: {total} records -> {out_path}",
        file=sys.stderr,
    )
    return total


if __name__ == "__main__":
    count = export()
    print(f"Exported {count} Freshchat users")
