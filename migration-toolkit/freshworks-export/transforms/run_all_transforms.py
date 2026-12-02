#!/usr/bin/env python3
"""Orchestrator: run all Freshdesk-to-Chatwoot transforms in order.

Reads from ../output/, writes to ../output/transformed/.
Each transform module exposes run(input_dir, output_dir) -> dict.
"""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path

# Add parent to path for sibling imports
sys.path.insert(0, str(Path(__file__).resolve().parent))

from normalize_phones import run as run_phones
from map_custom_attributes import run as run_custom_attrs
from map_labels import run as run_labels
from map_canned_responses import run as run_canned
from map_macros import run as run_macros
from map_automations import run as run_automations


def main() -> None:
    base = Path(__file__).resolve().parent.parent / "output"
    output_dir = base / "transformed"
    output_dir.mkdir(parents=True, exist_ok=True)

    print("=" * 60)
    print("Freshdesk -> Chatwoot Transform Pipeline")
    print(f"Input:  {base}")
    print(f"Output: {output_dir}")
    print("=" * 60)

    transforms = [
        ("normalize_phones", run_phones),
        ("map_custom_attributes", run_custom_attrs),
        ("map_labels", run_labels),
        ("map_canned_responses", run_canned),
        ("map_macros", run_macros),
        ("map_automations", run_automations),
    ]

    results: dict[str, dict] = {}
    overall_start = time.time()

    for name, fn in transforms:
        print(f"\n--- {name} ---")
        start = time.time()
        try:
            stats = fn(base, output_dir)
            elapsed = time.time() - start
            results[name] = {
                "status": "ok",
                "stats": stats,
                "duration_seconds": round(elapsed, 2),
            }
        except Exception as e:
            elapsed = time.time() - start
            print(f"[{name}] ERROR: {e}")
            results[name] = {
                "status": "error",
                "error": str(e),
                "duration_seconds": round(elapsed, 2),
            }

    overall_elapsed = time.time() - overall_start

    # Write summary manifest
    manifest = {
        "pipeline": "freshdesk_to_chatwoot_transforms",
        "duration_seconds": round(overall_elapsed, 2),
        "results": results,
    }
    manifest_path = output_dir / "transform_manifest.json"
    with open(manifest_path, "w") as f:
        json.dump(manifest, f, indent=2)

    print("\n" + "=" * 60)
    print(f"Transform pipeline complete in {overall_elapsed:.1f}s")
    print(f"Manifest: {manifest_path}")
    for name, result in results.items():
        status = result["status"]
        print(f"  {name}: {status}")
    print("=" * 60)

    # Exit non-zero if any transform errored
    if any(r["status"] == "error" for r in results.values()):
        sys.exit(1)


if __name__ == "__main__":
    main()
