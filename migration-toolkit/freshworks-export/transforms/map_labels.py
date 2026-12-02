"""Map Freshdesk tags to Chatwoot labels.

Normalization rules:
  - Lowercase
  - Replace spaces and hyphens with underscores
  - Strip all chars except a-z, 0-9, underscore
  - Collapse consecutive underscores
  - Strip leading/trailing underscores
  - Deduplicate (multiple FD tags may normalize to same label)

Output: JSON array of Chatwoot label payloads {title, description, color}.
"""

from __future__ import annotations

import json
import re
from pathlib import Path


def normalize_label(raw: str) -> str:
    """Normalize a Freshdesk tag name to a Chatwoot label title."""
    label = raw.lower()
    label = label.replace(" ", "_").replace("-", "_")
    label = re.sub(r"[^a-z0-9_]", "", label)
    label = re.sub(r"_+", "_", label)
    label = label.strip("_")
    return label


def run(input_dir: Path, output_dir: Path) -> dict:
    """Read tags NDJSON, write Chatwoot labels JSON."""
    input_file = input_dir / "freshdesk_tags.ndjson"
    output_file = output_dir / "labels.json"

    if not input_file.exists():
        print(f"[map_labels] SKIP: {input_file} not found")
        return {"total": 0, "mapped": 0, "deduped": 0}

    total = 0
    seen: set[str] = set()
    labels: list[dict] = []

    with open(input_file, "r") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            record = json.loads(line)
            total += 1

            # Freshdesk tags have "name" field (or could be "tag")
            raw_name = record.get("name") or record.get("tag") or ""
            if not raw_name:
                continue

            normalized = normalize_label(raw_name)
            if not normalized or normalized in seen:
                continue

            seen.add(normalized)
            labels.append(
                {
                    "title": normalized,
                    "description": f"Imported from Freshdesk tag: {raw_name}",
                    "color": None,  # Let Chatwoot assign default
                    "show_on_sidebar": True,
                    "freshdesk_tag_name": raw_name,
                    "freshdesk_tag_id": record.get("id"),
                }
            )

    deduped = total - len(labels)

    with open(output_file, "w") as f:
        json.dump(labels, f, indent=2)

    stats = {"total": total, "mapped": len(labels), "deduped": deduped}
    print(f"[map_labels] {stats}")
    return stats


if __name__ == "__main__":
    base = Path(__file__).resolve().parent.parent / "output"
    out = base / "transformed"
    out.mkdir(parents=True, exist_ok=True)
    run(base, out)
