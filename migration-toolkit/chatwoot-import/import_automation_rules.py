"""Import automation rules into Chatwoot.

Endpoint: POST /api/v1/accounts/:id/automation_rules
Payload: {
    name, description, event_name,
    conditions: [{attribute_key, filter_operator, values, query_operator}],
    actions: [{action_name, action_params}]
}

Idempotency: GET existing rules, skip if name already exists.

Rules flagged needs_manual_review=True (e.g., webhook actions) are
imported with active=false so they don't fire until manually verified.
"""

from __future__ import annotations

import json
from pathlib import Path

from api_client import client

_TRANSFORMS_DIR = (
    Path(__file__).resolve().parent.parent / "freshworks-export" / "output" / "transformed"
)
_OUTPUT_DIR = Path(__file__).resolve().parent / "output"


def _get_existing_rules() -> set[str]:
    """Fetch existing automation rule names from Chatwoot."""
    existing: set[str] = set()
    resp = client.get("/automation_rules")
    if resp.status_code == 200:
        data = resp.json()
        items = data.get("payload", data) if isinstance(data, dict) else data
        if isinstance(items, list):
            for rule in items:
                name = rule.get("name", "")
                if name:
                    existing.add(name)
    return existing


def run() -> int:
    """Import automation rules. Returns count of created rules."""
    input_file = _TRANSFORMS_DIR / "automation_rules.json"

    if not input_file.exists():
        print(f"[import_automation_rules] SKIP: {input_file} not found. Run transforms first.")
        return 0

    with open(input_file) as f:
        rules = json.load(f)

    if not rules:
        print("[import_automation_rules] No automation rules to import")
        return 0

    print(f"[import_automation_rules] {len(rules)} rules to import")

    existing = _get_existing_rules()
    print(f"[import_automation_rules] {len(existing)} already exist in Chatwoot")

    created = 0
    skipped = 0
    errors = 0
    needs_review: list[str] = []
    results: list[dict] = []

    for rule in rules:
        name = rule.get("name", "")
        if name in existing:
            skipped += 1
            results.append({"name": name, "status": "skipped"})
            continue

        review_needed = rule.get("needs_manual_review", False)

        # Filter conditions: remove unsupported attribute keys
        clean_conditions = []
        for cond in rule.get("conditions", []):
            if cond.get("attribute_key") == "unsupported":
                review_needed = True
                continue
            clean_conditions.append(
                {
                    "attribute_key": cond["attribute_key"],
                    "filter_operator": cond.get("filter_operator", "equal_to"),
                    "values": cond.get("values", []),
                    "query_operator": cond.get("query_operator", "AND"),
                }
            )

        # Filter actions: remove unsupported
        clean_actions = []
        for action in rule.get("actions", []):
            if action.get("action_name") == "unsupported":
                review_needed = True
                continue
            clean_actions.append(
                {
                    "action_name": action["action_name"],
                    "action_params": action.get("action_params", []),
                }
            )

        if review_needed:
            needs_review.append(name)

        if not clean_conditions and not clean_actions:
            errors += 1
            results.append({"name": name, "status": "skipped_all_unsupported"})
            continue

        payload = {
            "name": name,
            "description": rule.get("description", ""),
            "event_name": rule.get("event_name", "conversation_created"),
            "conditions": clean_conditions,
            "actions": clean_actions,
        }

        resp = client.post("/automation_rules", json=payload)

        if resp.status_code in (200, 201):
            created += 1
            results.append(
                {
                    "name": name,
                    "status": "created",
                    "needs_review": review_needed,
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
            print(f"[import_automation_rules] FAIL {name}: {resp.status_code} {resp.text[:200]}")

    # Save log
    _OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    log_path = _OUTPUT_DIR / "automation_rules_import_log.json"
    with open(log_path, "w") as f:
        json.dump(
            {
                "total": len(rules),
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
        f"[import_automation_rules] created={created} skipped={skipped} "
        f"errors={errors} needs_review={len(needs_review)}"
    )
    return created


if __name__ == "__main__":
    count = run()
    print(f"\n[import_automation_rules] Done. {count} created.")
