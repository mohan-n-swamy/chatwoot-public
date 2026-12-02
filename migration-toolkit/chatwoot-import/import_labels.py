"""Import labels into Chatwoot.

Endpoint: POST /api/v1/accounts/:id/labels
Payload: { title, description, color, show_on_sidebar }

Idempotency: GET existing labels first, skip if title already exists.
"""

from __future__ import annotations

import json
from pathlib import Path

from api_client import client

_TRANSFORMS_DIR = (
    Path(__file__).resolve().parent.parent / "freshworks-export" / "output" / "transformed"
)
_OUTPUT_DIR = Path(__file__).resolve().parent / "output"


def _get_existing_labels() -> set[str]:
    """Fetch existing label titles from Chatwoot."""
    existing: set[str] = set()
    resp = client.get("/labels")
    if resp.status_code == 200:
        data = resp.json()
        labels = data.get("payload", data) if isinstance(data, dict) else data
        if isinstance(labels, list):
            for label in labels:
                title = label.get("title", "")
                if title:
                    existing.add(title)
    return existing


def run() -> int:
    """Import labels. Returns count of created labels."""
    input_file = _TRANSFORMS_DIR / "labels.json"

    if not input_file.exists():
        print(f"[import_labels] SKIP: {input_file} not found. Run transforms first.")
        return 0

    with open(input_file) as f:
        labels = json.load(f)

    if not labels:
        print("[import_labels] No labels to import")
        return 0

    print(f"[import_labels] {len(labels)} labels to import")

    existing = _get_existing_labels()
    print(f"[import_labels] {len(existing)} labels already exist in Chatwoot")

    created = 0
    skipped = 0
    errors = 0
    results: list[dict] = []

    for label in labels:
        title = label.get("title", "")
        if title in existing:
            skipped += 1
            results.append({"title": title, "status": "skipped", "reason": "already_exists"})
            continue

        payload: dict = {
            "title": title,
            "description": label.get("description", ""),
            "show_on_sidebar": label.get("show_on_sidebar", True),
        }
        if label.get("color"):
            payload["color"] = label["color"]

        resp = client.post("/labels", json=payload)

        if resp.status_code in (200, 201):
            created += 1
            results.append({"title": title, "status": "created"})
        else:
            errors += 1
            results.append(
                {
                    "title": title,
                    "status": "error",
                    "http_status": resp.status_code,
                    "response": resp.text[:300],
                }
            )
            print(f"[import_labels] FAIL {title}: {resp.status_code} {resp.text[:200]}")

    # Save log
    _OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    log_path = _OUTPUT_DIR / "labels_import_log.json"
    with open(log_path, "w") as f:
        json.dump(
            {
                "total": len(labels),
                "created": created,
                "skipped": skipped,
                "errors": errors,
                "details": results,
            },
            f,
            indent=2,
        )

    print(f"[import_labels] created={created} skipped={skipped} errors={errors}")
    return created


if __name__ == "__main__":
    count = run()
    print(f"\n[import_labels] Done. {count} created.")
