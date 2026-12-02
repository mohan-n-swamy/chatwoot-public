"""Import custom attribute definitions into Chatwoot.

Endpoint: POST /api/v1/accounts/:id/custom_attribute_definitions
Payload: {
    attribute_display_name,
    attribute_display_type,  # text, number, link, date, list, checkbox
    attribute_key,
    attribute_description,
    attribute_model,         # conversation_attribute or contact_attribute
    attribute_values         # only for list type
}

Idempotency: GET existing definitions first, skip if attribute_key already exists.
"""

from __future__ import annotations

import json
from pathlib import Path

from api_client import client

_TRANSFORMS_DIR = (
    Path(__file__).resolve().parent.parent / "freshworks-export" / "output" / "transformed"
)
_OUTPUT_DIR = Path(__file__).resolve().parent / "output"


def _get_existing_attributes() -> set[str]:
    """Fetch existing custom attribute keys from Chatwoot."""
    existing: set[str] = set()
    for model in ("conversation_attribute", "contact_attribute"):
        resp = client.get(
            "/custom_attribute_definitions",
            params={"attribute_model": model},
        )
        if resp.status_code == 200:
            data = (
                resp.json().get("data", resp.json())
                if isinstance(resp.json(), dict)
                else resp.json()
            )
            if isinstance(data, list):
                for attr in data:
                    key = attr.get("attribute_key", "")
                    if key:
                        existing.add(key)
    return existing


def run() -> int:
    """Import custom attribute definitions. Returns count of created attributes."""
    input_file = _TRANSFORMS_DIR / "custom_attribute_definitions.json"

    if not input_file.exists():
        print(f"[import_custom_attributes] SKIP: {input_file} not found. Run transforms first.")
        return 0

    with open(input_file) as f:
        attributes = json.load(f)

    if not attributes:
        print("[import_custom_attributes] No attributes to import")
        return 0

    print(f"[import_custom_attributes] {len(attributes)} definitions to import")

    # Check existing to avoid duplicates
    existing = _get_existing_attributes()
    print(f"[import_custom_attributes] {len(existing)} attributes already exist in Chatwoot")

    created = 0
    skipped = 0
    errors = 0
    results: list[dict] = []

    for attr in attributes:
        key = attr.get("attribute_key", "")
        if key in existing:
            skipped += 1
            results.append({"key": key, "status": "skipped", "reason": "already_exists"})
            continue

        payload = {
            "attribute_display_name": attr["attribute_display_name"],
            "attribute_display_type": attr["attribute_display_type"],
            "attribute_key": key,
            "attribute_description": attr.get("attribute_description", ""),
            "attribute_model": attr.get("attribute_model", "conversation_attribute"),
        }

        # Add values for list-type attributes
        if attr["attribute_display_type"] == "list" and attr.get("attribute_values"):
            payload["attribute_values"] = attr["attribute_values"]

        resp = client.post("/custom_attribute_definitions", json=payload)

        if resp.status_code in (200, 201):
            created += 1
            results.append({"key": key, "status": "created", "id": resp.json().get("id")})
        else:
            errors += 1
            results.append(
                {
                    "key": key,
                    "status": "error",
                    "http_status": resp.status_code,
                    "response": resp.text[:300],
                }
            )
            print(f"[import_custom_attributes] FAIL {key}: {resp.status_code} {resp.text[:200]}")

    # Save log
    _OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    log_path = _OUTPUT_DIR / "custom_attributes_import_log.json"
    with open(log_path, "w") as f:
        json.dump(
            {
                "total": len(attributes),
                "created": created,
                "skipped": skipped,
                "errors": errors,
                "details": results,
            },
            f,
            indent=2,
        )

    print(f"[import_custom_attributes] created={created} skipped={skipped} errors={errors}")
    return created


if __name__ == "__main__":
    count = run()
    print(f"\n[import_custom_attributes] Done. {count} created.")
