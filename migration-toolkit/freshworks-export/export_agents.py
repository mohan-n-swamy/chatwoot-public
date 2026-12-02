"""
Export all agents from Freshdesk.

API: GET /api/v2/agents?per_page=100&page=N
Auth: Basic (API key as username, 'X' as password)
Output: output/freshdesk_agents.ndjson
"""

import json
import sys

from config import ensure_output_dir, validate_freshdesk
from rate_limiter import freshdesk_get

PER_PAGE = 100


def export() -> int:
    """Export all Freshdesk agents. Returns count of exported records."""
    validate_freshdesk()
    out_path = ensure_output_dir() / "freshdesk_agents.ndjson"
    total = 0
    page = 1

    with open(out_path, "w") as f:
        while True:
            try:
                resp = freshdesk_get("/agents", params={"per_page": PER_PAGE, "page": page})
                agents = resp.json()
            except Exception as e:
                print(f"  Error fetching agents page {page}: {e}", file=sys.stderr)
                break

            if not agents:
                break

            for agent in agents:
                f.write(json.dumps(agent, default=str) + "\n")

            total += len(agents)
            print(f"  Exported {total} agents (page {page})", file=sys.stderr)

            if len(agents) < PER_PAGE:
                break
            page += 1

    print(f"  Agents complete: {total} records -> {out_path}", file=sys.stderr)
    return total


if __name__ == "__main__":
    count = export()
    print(f"Exported {count} agents")
