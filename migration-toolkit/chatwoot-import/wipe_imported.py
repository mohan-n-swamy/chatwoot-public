#!/usr/bin/env python3
"""Wipe imported entities from Chatwoot — idempotent cleanup for re-import.

Reads the per-step import logs in output/ and deletes ONLY the entities this
pipeline created (status == "created"). Entities already deleted (or never
created) are skipped, so the script is safely re-runnable.

Scope: the 5 config entity types from run_full_import.py. Contacts are
EXCLUDED by default (47K records, bulk-imported via CSV) — pass --contacts
to wipe them too. Pass --all to delete every entity of each type regardless
of the import logs (use on a throwaway instance only).

Usage:
    python wipe_imported.py            # wipe entities recorded as created
    python wipe_imported.py --all      # wipe ALL entities of each type
    python wipe_imported.py --contacts # also wipe contacts (slow)
"""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path

from api_client import client

_OUTPUT_DIR = Path(__file__).resolve().parent / "output"

# entity type -> (list endpoint, delete endpoint template, import log file,
#                 key field in both the API response and the import log)
_ENTITIES: dict[str, dict] = {
    "automation_rules": {
        "list": "/automation_rules",
        "delete": "/automation_rules/{id}",
        "log": "automation_rules_import_log.json",
        "key": "name",
    },
    "macros": {
        "list": "/macros",
        "delete": "/macros/{id}",
        "log": "macros_import_log.json",
        "key": "name",
    },
    "canned_responses": {
        "list": "/canned_responses",
        "delete": "/canned_responses/{id}",
        "log": "canned_responses_import_log.json",
        "key": "short_code",
    },
    "labels": {
        "list": "/labels",
        "delete": "/labels/{id}",
        "log": "labels_import_log.json",
        "key": "title",
    },
    "custom_attribute_definitions": {
        "list": "/custom_attribute_definitions",
        "delete": "/custom_attribute_definitions/{id}",
        "log": "custom_attributes_import_log.json",
        "key": "attribute_key",
    },
}


def _created_keys_from_log(log_file: str, key: str) -> set[str] | None:
    """Read an import log and return the key values of created entities.

    Returns None if the log doesn't exist (nothing was imported).
    """
    path = _OUTPUT_DIR / log_file
    if not path.exists():
        return None
    with open(path) as f:
        log = json.load(f)
    return {d[key] for d in log.get("details", []) if d.get("status") == "created" and d.get(key)}


def _list_entities(list_path: str) -> list[dict]:
    """Fetch all entities of a type. Handles both bare-array and payload-wrapped responses."""
    resp = client.get(list_path)
    if resp.status_code != 200:
        print(f"  LIST FAIL {list_path}: {resp.status_code} {resp.text[:200]}")
        return []
    body = resp.json()
    if isinstance(body, list):
        return body
    return body.get("payload", body.get("data", []))


def wipe_entity_type(name: str, spec: dict, wipe_all: bool) -> dict:
    """Delete entities of one type. Returns a result summary dict."""
    created_keys = None if wipe_all else _created_keys_from_log(spec["log"], spec["key"])
    if not wipe_all and created_keys is None:
        print(f"[{name}] no import log — skipping (nothing to wipe)")
        return {"status": "skipped", "reason": "no_import_log"}

    entities = _list_entities(spec["list"])
    deleted = 0
    failed = 0
    skipped = 0

    for ent in entities:
        ent_key = ent.get(spec["key"], "")
        ent_id = ent.get("id")
        if ent_id is None:
            continue
        if not wipe_all and ent_key not in created_keys:
            skipped += 1
            continue
        resp = client.delete(spec["delete"].format(id=ent_id))
        if resp.status_code in (200, 204):
            deleted += 1
        else:
            failed += 1
            print(f"  DELETE FAIL {name} id={ent_id} ({ent_key}): {resp.status_code}")

    print(f"[{name}] deleted={deleted} skipped={skipped} failed={failed}")
    return {"status": "ok", "deleted": deleted, "skipped": skipped, "failed": failed}


def wipe_contacts() -> dict:
    """Delete all contacts page by page. SLOW for large imports — explicit opt-in."""
    deleted = 0
    failed = 0
    while True:
        # Always fetch page 1: deletion shifts later pages backward.
        resp = client.get("/contacts", params={"page": 1})
        if resp.status_code != 200:
            print(f"  LIST FAIL /contacts: {resp.status_code}")
            break
        contacts = resp.json().get("payload", [])
        if not contacts:
            break
        for c in contacts:
            resp = client.delete(f"/contacts/{c['id']}")
            if resp.status_code in (200, 204):
                deleted += 1
            else:
                failed += 1
        if deleted and deleted % 500 == 0:
            print(f"  ...{deleted} contacts deleted")
    print(f"[contacts] deleted={deleted} failed={failed}")
    return {"status": "ok", "deleted": deleted, "failed": failed}


def main() -> None:
    wipe_all = "--all" in sys.argv
    include_contacts = "--contacts" in sys.argv

    print("=" * 60)
    print(f"Chatwoot Import Wipe ({'ALL entities' if wipe_all else 'created-only'})")
    print("=" * 60)

    results: dict[str, dict] = {}
    start = time.time()

    # Reverse of import order: rules first so nothing fires mid-wipe.
    for name, spec in _ENTITIES.items():
        results[name] = wipe_entity_type(name, spec, wipe_all)

    if include_contacts:
        results["contacts"] = wipe_contacts()

    _OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    manifest_path = _OUTPUT_DIR / "wipe_manifest.json"
    with open(manifest_path, "w") as f:
        json.dump(
            {
                "pipeline": "chatwoot_import_wipe",
                "mode": "all" if wipe_all else "created_only",
                "contacts_included": include_contacts,
                "duration_seconds": round(time.time() - start, 2),
                "results": results,
            },
            f,
            indent=2,
        )
    print(f"\nWipe complete. Manifest: {manifest_path}")

    if any(r.get("failed") for r in results.values()):
        sys.exit(1)


if __name__ == "__main__":
    main()
