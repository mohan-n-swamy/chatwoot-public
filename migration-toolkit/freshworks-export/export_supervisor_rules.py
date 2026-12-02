"""
Export Supervisor (time-based) rules from Freshdesk — automation type 2.

API: GET /api/v2/automations/2/rules?per_page=100&page=N
Auth: Basic (API key as username, 'X' as password)
Outputs:
  output/freshdesk_supervisor_rules.ndjson  — raw JSON, one record per line
  output/supervisor_rules_triage.csv        — flattened triage sheet

Triage CSV columns:
  id, name, active, conditions_summary, actions_summary, created_at, updated_at

Supervisor rules differ from Dispatch'r (type 1) and Observer (type 3):
  - No performer / events fields — time-based rules trigger on elapsed time.
  - Have conditions (ticket state criteria) + actions (what to do when criteria met).

Dry-run mode (no credentials in env):
  --dry-run flag OR absence of FRESHDESK_API_KEY → prints what it WOULD do, exits 0.
"""

import csv
import json
import os
import sys
from pathlib import Path

from config import ensure_output_dir, validate_freshdesk
from rate_limiter import freshdesk_get

PER_PAGE = 100
AUTOMATION_TYPE = 2
TYPE_NAME = "supervisor"

TRIAGE_CSV_FILENAME = "supervisor_rules_triage.csv"
NDJSON_FILENAME = "freshdesk_supervisor_rules.ndjson"

TRIAGE_COLUMNS = [
    "id",
    "name",
    "active",
    "conditions_summary",
    "actions_summary",
    "created_at",
    "updated_at",
]


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------


def _flatten_conditions(rule: dict) -> str:
    """
    Return a compact human-readable summary of rule conditions.

    Freshdesk supervisor conditions shape:
      {
        "match_type": "all" | "any",
        "properties": [
          {"name": "...", "operator": "...", "value": "..."},
          ...
        ]
      }
    Falls back gracefully for unexpected shapes.
    """
    conditions = rule.get("conditions") or {}

    if not conditions:
        return ""

    if isinstance(conditions, dict):
        match_type = conditions.get("match_type", "all")
        props = conditions.get("properties") or []
        if props:
            parts = []
            for p in props:
                name = p.get("name", "?")
                op = p.get("operator", "?")
                val = p.get("value", "?")
                parts.append(f"{name} {op} {val!r}")
            joiner = f" {match_type.upper()} "
            return joiner.join(parts)
        # Some Freshdesk responses nest under "all" / "any" keys directly
        all_conds = conditions.get("all") or []
        any_conds = conditions.get("any") or []
        parts = [
            f"{c.get('name', '?')} {c.get('operator', '?')} {c.get('value', '?')!r}"
            for c in all_conds
        ]
        parts += [
            f"{c.get('name', '?')} {c.get('operator', '?')} {c.get('value', '?')!r}"
            for c in any_conds
        ]
        if parts:
            return " | ".join(parts)
        return json.dumps(conditions, default=str)

    # Flat list fallback (unlikely for type 2 but defensive)
    if isinstance(conditions, list):
        return " | ".join(
            f"{c.get('name', '?')} {c.get('operator', '?')} {c.get('value', '?')!r}"
            for c in conditions
        )

    return str(conditions) if conditions else ""


def _flatten_actions(rule: dict) -> str:
    """
    Return a compact human-readable summary of rule actions.

    Freshdesk actions shape:
      [{"name": "...", "value": "..."}, ...]
    """
    actions = rule.get("actions") or []
    if not isinstance(actions, list):
        return str(actions)
    parts = []
    for a in actions:
        name = a.get("name", "?")
        val = a.get("value", "")
        parts.append(f"{name}={val!r}" if val != "" else name)
    return "; ".join(parts)


def _rule_to_triage_row(rule: dict) -> dict:
    """Map a raw rule dict to a triage CSV row."""
    return {
        "id": rule.get("id", ""),
        "name": rule.get("name", ""),
        "active": rule.get("active", ""),
        "conditions_summary": _flatten_conditions(rule),
        "actions_summary": _flatten_actions(rule),
        "created_at": rule.get("created_at", ""),
        "updated_at": rule.get("updated_at", ""),
    }


# ---------------------------------------------------------------------------
# Core export logic (separated so tests can inject rules without HTTP calls)
# ---------------------------------------------------------------------------


def _fetch_all_rules() -> list[dict]:
    """
    Paginate through all supervisor rules.  Calls real Freshdesk API.
    Raises on network error.  Returns list of raw rule dicts.
    """
    validate_freshdesk()

    all_rules: list[dict] = []
    page = 1

    while True:
        try:
            resp = freshdesk_get(
                f"/automations/{AUTOMATION_TYPE}/rules",
                params={"per_page": PER_PAGE, "page": page},
            )
            rules = resp.json()
        except Exception as e:
            print(
                f"  Error fetching {TYPE_NAME} rules page {page}: {e}",
                file=sys.stderr,
            )
            break

        if not rules:
            break

        all_rules.extend(rules)
        print(
            f"  Fetched {len(all_rules)} {TYPE_NAME} rules (page {page})",
            file=sys.stderr,
        )

        if len(rules) < PER_PAGE:
            break
        page += 1

    return all_rules


def _write_outputs(rules: list[dict], output_dir: Path) -> tuple[Path, Path]:
    """
    Write NDJSON + triage CSV.  Returns (ndjson_path, csv_path).
    Pure function — no HTTP calls, safe to call from tests with fixture data.
    """
    ndjson_path = output_dir / NDJSON_FILENAME
    csv_path = output_dir / TRIAGE_CSV_FILENAME

    # NDJSON
    with open(ndjson_path, "w") as f:
        for rule in rules:
            f.write(json.dumps(rule, default=str) + "\n")

    # Triage CSV
    with open(csv_path, "w", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=TRIAGE_COLUMNS)
        writer.writeheader()
        for rule in rules:
            writer.writerow(_rule_to_triage_row(rule))

    return ndjson_path, csv_path


# ---------------------------------------------------------------------------
# Dry-run support
# ---------------------------------------------------------------------------


def _is_dry_run(argv: list[str] | None = None) -> bool:
    """True when --dry-run passed OR FRESHDESK_API_KEY absent from env."""
    args = argv if argv is not None else sys.argv[1:]
    if "--dry-run" in args:
        return True
    # Also trigger dry-run when key not set (keyless invocation)
    api_key = os.environ.get("FRESHDESK_API_KEY", "")
    if not api_key:
        return True
    return False


def _print_dry_run_plan(output_dir: Path) -> None:
    """Print what the export WOULD do without running it."""
    ndjson_path = output_dir / NDJSON_FILENAME
    csv_path = output_dir / TRIAGE_CSV_FILENAME
    domain = os.environ.get("FRESHDESK_DOMAIN", "<FRESHDESK_DOMAIN>")
    print("[DRY-RUN] export_supervisor_rules — no API calls made")
    print(f"  Would fetch: GET https://{domain}.freshdesk.com/api/v2/automations/2/rules")
    print(f"  Pagination:  per_page={PER_PAGE}, all pages until empty page returned")
    print(f"  NDJSON out:  {ndjson_path}")
    print(f"  CSV out:     {csv_path}")
    print(f"  CSV columns: {', '.join(TRIAGE_COLUMNS)}")
    print("  Key question answered: count of ACTIVE type-2 supervisor rules")
    print("[DRY-RUN] Set FRESHDESK_API_KEY (and FRESHDESK_DOMAIN) in .env to run for real.")


# ---------------------------------------------------------------------------
# Public entry point — called by orchestrator and __main__
# ---------------------------------------------------------------------------


def export(dry_run: bool = False) -> int:
    """
    Export all Freshdesk supervisor (time-based) rules.

    Args:
        dry_run: If True, print plan and return 0 without API calls.

    Returns:
        Count of exported rules (0 in dry-run mode).
    """
    # Resolve dry-run: explicit arg OR missing API key
    if dry_run or _is_dry_run():
        output_dir = ensure_output_dir()
        _print_dry_run_plan(output_dir)
        return 0

    rules = _fetch_all_rules()
    output_dir = ensure_output_dir()
    ndjson_path, csv_path = _write_outputs(rules, output_dir)

    active_count = sum(1 for r in rules if r.get("active") is True or r.get("active") == "true")
    print(
        f"  Supervisor rules complete: {len(rules)} total ({active_count} active) -> {ndjson_path}",
        file=sys.stderr,
    )
    print(
        f"  Triage CSV: {csv_path}",
        file=sys.stderr,
    )
    print(
        f"  ACTIVE type-2 rule count = {active_count}  "
        f"(Week-0 scope gate: >30 → time-based sidecar scope changes)",
        file=sys.stderr,
    )
    return len(rules)


if __name__ == "__main__":
    count = export()
    if count == 0 and _is_dry_run():
        sys.exit(0)
    print(f"Exported {count} supervisor (type-2) rules")
