"""Import macros into Chatwoot.

Endpoint: POST /api/v1/accounts/:id/macros
Payload: { name, actions: [{action_name, action_params}], visibility }

Idempotency: GET existing macros, skip if name already exists.
Macros with unsupported actions are imported but logged for manual review.
"""

from __future__ import annotations

import json
from pathlib import Path

from api_client import client

_TRANSFORMS_DIR = (
    Path(__file__).resolve().parent.parent / "freshworks-export" / "output" / "transformed"
)
_OUTPUT_DIR = Path(__file__).resolve().parent / "output"


def _get_existing_macros() -> set[str]:
    """Fetch existing macro names from Chatwoot."""
    existing: set[str] = set()
    resp = client.get("/macros")
    if resp.status_code == 200:
        data = resp.json()
        items = data.get("payload", data) if isinstance(data, dict) else data
        if isinstance(items, list):
            for macro in items:
                name = macro.get("name", "")
                if name:
                    existing.add(name)
    return existing


def run() -> int:
    """Import macros. Returns count of created macros."""
    input_file = _TRANSFORMS_DIR / "macros.json"

    if not input_file.exists():
        print(f"[import_macros] SKIP: {input_file} not found. Run transforms first.")
        return 0

    with open(input_file) as f:
        macros = json.load(f)

    if not macros:
        print("[import_macros] No macros to import")
        return 0

    print(f"[import_macros] {len(macros)} macros to import")

    existing = _get_existing_macros()
    print(f"[import_macros] {len(existing)} already exist in Chatwoot")

    created = 0
    skipped = 0
    errors = 0
    needs_review: list[str] = []
    results: list[dict] = []

    for macro in macros:
        name = macro.get("name", "")
        if name in existing:
            skipped += 1
            results.append({"name": name, "status": "skipped"})
            continue

        # Filter out unsupported actions for the API payload,
        # but keep them in logs for manual review
        clean_actions = []
        has_unsupported = False
        for action in macro.get("actions", []):
            if action.get("action_name") == "unsupported":
                has_unsupported = True
                continue
            clean_actions.append(
                {
                    "action_name": action["action_name"],
                    "action_params": action.get("action_params", []),
                }
            )

        if has_unsupported:
            needs_review.append(name)

        if not clean_actions:
            # All actions were unsupported -- skip but log
            errors += 1
            results.append(
                {
                    "name": name,
                    "status": "skipped_all_unsupported",
                    "original_actions": macro.get("actions", []),
                }
            )
            continue

        payload = {
            "name": name,
            "actions": clean_actions,
            "visibility": macro.get("visibility", "global"),
        }

        resp = client.post("/macros", json=payload)

        if resp.status_code in (200, 201):
            created += 1
            results.append(
                {
                    "name": name,
                    "status": "created",
                    "has_unsupported_actions": has_unsupported,
                }
            )
        else:
            errors += 1
            results.append(
                {
                    "name": name,
                    "status": "error",
                    "http_status": resp.status_code,
                    "response": resp.text[:300],
                }
            )
            print(f"[import_macros] FAIL {name}: {resp.status_code} {resp.text[:200]}")

    # Save log
    _OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    log_path = _OUTPUT_DIR / "macros_import_log.json"
    with open(log_path, "w") as f:
        json.dump(
            {
                "total": len(macros),
                "created": created,
                "skipped": skipped,
                "errors": errors,
                "needs_manual_review": needs_review,
                "details": results,
            },
            f,
            indent=2,
        )

    print(
        f"[import_macros] created={created} skipped={skipped} "
        f"errors={errors} needs_review={len(needs_review)}"
    )
    return created


if __name__ == "__main__":
    count = run()
    print(f"\n[import_macros] Done. {count} created.")
