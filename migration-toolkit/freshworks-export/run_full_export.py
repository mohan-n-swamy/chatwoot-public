"""
Full export orchestrator for Freshworks data.

Runs all export scripts in order, writes a manifest.json with:
- Entity counts
- File paths
- Timestamps
- Total duration

Usage:
    python run_full_export.py
"""

import json
import sys
import time
from datetime import datetime, timezone

from config import ensure_output_dir

# Import all export modules
import export_agents
import export_automations
import export_canned_responses
import export_contacts
import export_fc_users
import export_groups
import export_scenario_automations
import export_solutions
import export_supervisor_rules
import export_tags
import export_ticket_fields

# Ordered list of (name, module, output_filename)
EXPORT_STEPS: list[tuple[str, object, str]] = [
    ("agents", export_agents, "freshdesk_agents.ndjson"),
    ("groups", export_groups, "freshdesk_groups.ndjson"),
    ("contacts", export_contacts, "freshdesk_contacts.ndjson"),
    ("ticket_fields", export_ticket_fields, "freshdesk_ticket_fields.ndjson"),
    ("canned_responses", export_canned_responses, "freshdesk_canned_responses.ndjson"),
    ("scenario_automations", export_scenario_automations, "freshdesk_macros.ndjson"),
    ("automations", export_automations, "freshdesk_automations.ndjson"),
    ("supervisor_rules", export_supervisor_rules, "freshdesk_supervisor_rules.ndjson"),
    ("solutions", export_solutions, "freshdesk_kb_articles.ndjson"),
    ("tags", export_tags, "freshdesk_tags.ndjson"),
    ("freshchat_users", export_fc_users, "freshchat_users.ndjson"),
]


def run_full_export() -> dict:
    """
    Run all export scripts in order. Returns manifest dict.

    Continues past failures -- each entity is independent.
    """
    output_dir = ensure_output_dir()
    start_time = datetime.now(timezone.utc)
    start_ts = time.monotonic()

    manifest = {
        "export_started": start_time.isoformat(),
        "export_completed": None,
        "duration_seconds": None,
        "entities": {},
        "errors": [],
    }

    print("=" * 60, file=sys.stderr)
    print("Freshworks Full Export", file=sys.stderr)
    print(f"Started: {start_time.isoformat()}", file=sys.stderr)
    print("=" * 60, file=sys.stderr)

    for name, module, filename in EXPORT_STEPS:
        print(f"\n--- Exporting: {name} ---", file=sys.stderr)
        entity_start = time.monotonic()

        try:
            count = module.export()
            duration = time.monotonic() - entity_start
            file_path = str(output_dir / filename)

            manifest["entities"][name] = {
                "count": count,
                "file": file_path,
                "duration_seconds": round(duration, 1),
                "status": "ok",
            }
            print(
                f"  {name}: {count} records in {duration:.1f}s",
                file=sys.stderr,
            )

        except Exception as e:
            duration = time.monotonic() - entity_start
            error_msg = f"{name}: {type(e).__name__}: {e}"
            manifest["entities"][name] = {
                "count": 0,
                "file": None,
                "duration_seconds": round(duration, 1),
                "status": "error",
                "error": str(e),
            }
            manifest["errors"].append(error_msg)
            print(f"  ERROR: {error_msg}", file=sys.stderr)

    # Finalize
    end_time = datetime.now(timezone.utc)
    total_duration = time.monotonic() - start_ts
    manifest["export_completed"] = end_time.isoformat()
    manifest["duration_seconds"] = round(total_duration, 1)

    # Write manifest
    manifest_path = output_dir / "manifest.json"
    with open(manifest_path, "w") as f:
        json.dump(manifest, f, indent=2)

    # Summary
    total_records = sum(e["count"] for e in manifest["entities"].values())
    error_count = len(manifest["errors"])

    print("\n" + "=" * 60, file=sys.stderr)
    print(f"Export complete: {total_records} total records", file=sys.stderr)
    print(f"Duration: {total_duration:.1f}s", file=sys.stderr)
    if error_count:
        print(f"Errors: {error_count}", file=sys.stderr)
        for err in manifest["errors"]:
            print(f"  - {err}", file=sys.stderr)
    print(f"Manifest: {manifest_path}", file=sys.stderr)
    print("=" * 60, file=sys.stderr)

    return manifest


if __name__ == "__main__":
    manifest = run_full_export()
    # Print manifest to stdout (stderr has progress logs)
    print(json.dumps(manifest, indent=2))
