"""
Export automation rules from Freshdesk (Dispatch'r + Observer).

APIs:
  - GET /api/v2/automations/1/rules?per_page=100&page=N  (Dispatch'r — ticket creation)
  - GET /api/v2/automations/3/rules?per_page=100&page=N  (Observer — time/event triggers)
Auth: Basic (API key as username, 'X' as password)
Output: output/freshdesk_automations.ndjson

Each record is tagged with automation_type: "dispatch" or "observer".
"""

import json
import sys

from config import ensure_output_dir, validate_freshdesk
from rate_limiter import freshdesk_get

PER_PAGE = 100

AUTOMATION_TYPES = [
    (1, "dispatch"),
    (3, "observer"),
]


def _export_rules(type_id: int, type_name: str, f) -> int:
    """Export rules for a single automation type. Returns count."""
    total = 0
    page = 1

    while True:
        try:
            resp = freshdesk_get(
                f"/automations/{type_id}/rules",
                params={"per_page": PER_PAGE, "page": page},
            )
            rules = resp.json()
        except Exception as e:
            print(
                f"  Error fetching {type_name} rules page {page}: {e}",
                file=sys.stderr,
            )
            break

        if not rules:
            break

        for rule in rules:
            rule["automation_type"] = type_name
            f.write(json.dumps(rule, default=str) + "\n")

        total += len(rules)
        print(
            f"  Exported {total} {type_name} rules (page {page})",
            file=sys.stderr,
        )

        if len(rules) < PER_PAGE:
            break
        page += 1

    return total


def export() -> int:
    """Export all Freshdesk automation rules (Dispatch'r + Observer). Returns total count."""
    validate_freshdesk()
    out_path = ensure_output_dir() / "freshdesk_automations.ndjson"
    total = 0

    with open(out_path, "w") as f:
        for type_id, type_name in AUTOMATION_TYPES:
            count = _export_rules(type_id, type_name, f)
            total += count
            print(f"  {type_name}: {count} rules", file=sys.stderr)

    print(f"  Automations complete: {total} rules -> {out_path}", file=sys.stderr)
    return total


if __name__ == "__main__":
    count = export()
    print(f"Exported {count} automation rules")
