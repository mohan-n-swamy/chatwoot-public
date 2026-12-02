"""Map Freshdesk ticket fields to Chatwoot custom_attribute_definitions.

Freshdesk field types -> Chatwoot attribute_display_type:
  custom_text        -> text
  custom_dropdown    -> list
  custom_number      -> number
  custom_date_time   -> text  (Chatwoot has no native date type; store as ISO string)
  custom_checkbox    -> checkbox  (mapped to text with "true"/"false" values)
  custom_file        -> SKIP (Chatwoot has no file-type custom attribute)
  nested_field       -> list  (flatten to top-level choices)
  default_*          -> SKIP (built-in fields, not custom)

Output: JSON array of Chatwoot custom_attribute_definition payloads.
"""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Optional

# Freshdesk type -> Chatwoot display type
_TYPE_MAP: dict[str, str] = {
    "custom_text": "text",
    "custom_dropdown": "list",
    "custom_number": "number",
    "custom_date_time": "text",
    "custom_checkbox": "checkbox",
    "nested_field": "list",
}

# Fields to skip (built-in Freshdesk defaults, file uploads)
_SKIP_TYPES = {"custom_file"}


def _make_attribute_key(name: str) -> str:
    """Convert Freshdesk field name to a Chatwoot-safe attribute key.

    Strip cf_ prefix, lowercase, replace non-alphanumeric with underscore.
    """
    key = name.lower()
    if key.startswith("cf_"):
        key = key[3:]
    key = re.sub(r"[^a-z0-9]+", "_", key)
    key = key.strip("_")
    return key


def transform_field(field: dict) -> Optional[dict]:
    """Transform a single Freshdesk ticket field to Chatwoot format.

    Returns None if the field should be skipped.
    """
    fd_type = field.get("type", "")

    # Skip default (built-in) fields
    if fd_type.startswith("default_"):
        return None

    # Skip unsupported types
    if fd_type in _SKIP_TYPES:
        return None

    cw_type = _TYPE_MAP.get(fd_type)
    if cw_type is None:
        return None

    attr = {
        "attribute_display_name": field.get("label", field.get("name", "")),
        "attribute_display_type": cw_type,
        "attribute_key": _make_attribute_key(field.get("name", "")),
        "attribute_description": field.get("description") or "",
        "attribute_model": "conversation_attribute",  # ticket fields map to conversation scope
        "freshdesk_field_id": field.get("id"),
        "freshdesk_field_name": field.get("name"),
    }

    # Carry over choices for dropdown/nested fields
    choices = field.get("choices")
    if choices and cw_type == "list":
        if isinstance(choices, list):
            # Flatten nested choices if needed
            flat = []
            for c in choices:
                if isinstance(c, str):
                    flat.append(c)
                elif isinstance(c, dict):
                    flat.append(c.get("value", str(c)))
            attr["attribute_values"] = flat

    return attr


def run(input_dir: Path, output_dir: Path) -> dict:
    """Read ticket fields NDJSON, write Chatwoot custom attribute definitions JSON."""
    input_file = input_dir / "freshdesk_ticket_fields.ndjson"
    output_file = output_dir / "custom_attribute_definitions.json"

    if not input_file.exists():
        print(f"[map_custom_attributes] SKIP: {input_file} not found")
        return {"total": 0, "mapped": 0, "skipped": 0}

    total = 0
    mapped = 0
    skipped = 0
    attributes: list[dict] = []

    with open(input_file, "r") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            field = json.loads(line)
            total += 1

            attr = transform_field(field)
            if attr:
                attributes.append(attr)
                mapped += 1
            else:
                skipped += 1

    with open(output_file, "w") as f:
        json.dump(attributes, f, indent=2)

    stats = {"total": total, "mapped": mapped, "skipped": skipped}
    print(f"[map_custom_attributes] {stats}")
    return stats


if __name__ == "__main__":
    base = Path(__file__).resolve().parent.parent / "output"
    out = base / "transformed"
    out.mkdir(parents=True, exist_ok=True)
    run(base, out)
