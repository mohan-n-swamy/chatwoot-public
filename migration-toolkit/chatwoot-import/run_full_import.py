#!/usr/bin/env python3
"""Orchestrator: run full Chatwoot import pipeline in referential-integrity order.

Order (per day-1 export map):
  1. Custom attribute definitions (must exist before conversations reference them)
  2. Labels
  3. Contacts (bulk CSV upload)
  4. Canned responses
  5. Macros
  6. Automation rules (last, so rules don't fire during bulk import)

Agents, teams, and inboxes are manual (small count, need UI confirmation).
"""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path

from import_custom_attributes import run as run_custom_attrs
from import_labels import run as run_labels
from import_contacts import run as run_contacts
from import_canned_responses import run as run_canned
from import_macros import run as run_macros
from import_automation_rules import run as run_automations


_OUTPUT_DIR = Path(__file__).resolve().parent / "output"


def main() -> None:
    print("=" * 60)
    print("Chatwoot Full Import Pipeline")
    print("=" * 60)

    steps = [
        ("custom_attribute_definitions", run_custom_attrs),
        ("labels", run_labels),
        ("contacts", run_contacts),
        ("canned_responses", run_canned),
        ("macros", run_macros),
        ("automation_rules", run_automations),
    ]

    results: dict[str, dict] = {}
    overall_start = time.time()

    for name, fn in steps:
        print(f"\n{'=' * 60}")
        print(f"Step: {name}")
        print(f"{'=' * 60}")
        start = time.time()

        try:
            count = fn()
            elapsed = time.time() - start
            results[name] = {
                "status": "ok",
                "count": count,
                "duration_seconds": round(elapsed, 2),
            }
            print(f"[{name}] OK: {count} records in {elapsed:.1f}s")
        except Exception as e:
            elapsed = time.time() - start
            print(f"[{name}] ERROR: {e}")
            results[name] = {
                "status": "error",
                "error": str(e),
                "duration_seconds": round(elapsed, 2),
            }
            # Continue with next step -- don't abort entire pipeline

    overall_elapsed = time.time() - overall_start

    # Write pipeline manifest
    _OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    manifest = {
        "pipeline": "chatwoot_full_import",
        "duration_seconds": round(overall_elapsed, 2),
        "results": results,
    }
    manifest_path = _OUTPUT_DIR / "import_manifest.json"
    with open(manifest_path, "w") as f:
        json.dump(manifest, f, indent=2)

    print("\n" + "=" * 60)
    print(f"Import pipeline complete in {overall_elapsed:.1f}s")
    print(f"Manifest: {manifest_path}")
    for name, result in results.items():
        status = result["status"]
        count = result.get("count", "-")
        print(f"  {name}: {status} ({count} records)")
    print("=" * 60)

    # Exit non-zero if any step errored
    if any(r["status"] == "error" for r in results.values()):
        sys.exit(1)


if __name__ == "__main__":
    main()
