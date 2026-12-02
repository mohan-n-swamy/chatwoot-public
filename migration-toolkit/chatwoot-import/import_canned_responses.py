"""Import canned responses into Chatwoot.

Endpoint: POST /api/v1/accounts/:id/canned_responses
Payload: { short_code, content }

Idempotency: GET existing canned responses, skip if short_code already exists.
"""

from __future__ import annotations

import json
from pathlib import Path

from api_client import client

_TRANSFORMS_DIR = (
    Path(__file__).resolve().parent.parent / "freshworks-export" / "output" / "transformed"
)
_OUTPUT_DIR = Path(__file__).resolve().parent / "output"


def _get_existing_canned() -> set[str]:
    """Fetch existing canned response short_codes from Chatwoot."""
    existing: set[str] = set()
    resp = client.get("/canned_responses")
    if resp.status_code == 200:
        data = resp.json()
        items = data if isinstance(data, list) else data.get("payload", [])
        for item in items:
            code = item.get("short_code", "")
            if code:
                existing.add(code)
    return existing


def run() -> int:
    """Import canned responses. Returns count of created records."""
    input_file = _TRANSFORMS_DIR / "canned_responses.json"

    if not input_file.exists():
        print(f"[import_canned_responses] SKIP: {input_file} not found. Run transforms first.")
        return 0

    with open(input_file) as f:
        responses = json.load(f)

    if not responses:
        print("[import_canned_responses] No canned responses to import")
        return 0

    print(f"[import_canned_responses] {len(responses)} canned responses to import")

    existing = _get_existing_canned()
    print(f"[import_canned_responses] {len(existing)} already exist in Chatwoot")

    created = 0
    skipped = 0
    errors = 0
    results: list[dict] = []

    for cr in responses:
        short_code = cr.get("short_code", "")
        if short_code in existing:
            skipped += 1
            results.append({"short_code": short_code, "status": "skipped"})
            continue

        payload = {
            "short_code": short_code,
            "content": cr.get("content", ""),
        }

        resp = client.post("/canned_responses", json=payload)

        if resp.status_code in (200, 201):
            created += 1
            results.append({"short_code": short_code, "status": "created"})
        else:
            errors += 1
            results.append(
                {
                    "short_code": short_code,
                    "status": "error",
                    "http_status": resp.status_code,
                    "response": resp.text[:300],
                }
            )
            print(
                f"[import_canned_responses] FAIL {short_code}: {resp.status_code} {resp.text[:200]}"
            )

    # Save log
    _OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    log_path = _OUTPUT_DIR / "canned_responses_import_log.json"
    with open(log_path, "w") as f:
        json.dump(
            {
                "total": len(responses),
                "created": created,
                "skipped": skipped,
                "errors": errors,
                "details": results,
            },
            f,
            indent=2,
        )

    print(f"[import_canned_responses] created={created} skipped={skipped} errors={errors}")
    return created


if __name__ == "__main__":
    count = run()
    print(f"\n[import_canned_responses] Done. {count} created.")
