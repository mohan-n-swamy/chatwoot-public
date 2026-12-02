"""Import Freshdesk contacts into Chatwoot via CSV bulk import.

Chatwoot's CSV import endpoint: POST /api/v1/accounts/:id/contacts/import
Accepts a CSV file with columns matching contact fields.

Flow:
  1. Read phone-normalized contacts NDJSON (from transforms output)
  2. Build CSV with columns: name, phone_number, email, identifier, custom_attributes
  3. Upload CSV via multipart form POST
  4. Log results

For contacts with invalid phones, we still import them if they have an email.
Contacts with neither valid phone nor email are skipped.
"""

from __future__ import annotations

import csv
import io
import json
from pathlib import Path

from api_client import client


# Transforms output directory (relative to this file)
_TRANSFORMS_DIR = (
    Path(__file__).resolve().parent.parent / "freshworks-export" / "output" / "transformed"
)
_RAW_DIR = Path(__file__).resolve().parent.parent / "freshworks-export" / "output"
_OUTPUT_DIR = Path(__file__).resolve().parent / "output"

# CSV columns for Chatwoot contact import
_CSV_COLUMNS = [
    "name",
    "phone_number",
    "email",
    "identifier",
    "company_name",
]


def _build_csv(contacts: list[dict]) -> str:
    """Build CSV string from contact records."""
    output = io.StringIO()
    writer = csv.DictWriter(output, fieldnames=_CSV_COLUMNS, extrasaction="ignore")
    writer.writeheader()

    for c in contacts:
        row = {
            "name": c.get("name") or c.get("first_name") or "",
            "phone_number": c.get("phone_normalized") or "",
            "email": c.get("email") or "",
            "identifier": str(c.get("id", "")),
            "company_name": "",
        }
        writer.writerow(row)

    return output.getvalue()


def _load_contacts() -> list[dict]:
    """Load contacts from transforms output (phone-normalized) or raw export."""
    normalized_path = _TRANSFORMS_DIR / "contacts_phones_normalized.ndjson"
    raw_path = _RAW_DIR / "freshdesk_contacts.ndjson"

    source = normalized_path if normalized_path.exists() else raw_path

    if not source.exists():
        print(f"[import_contacts] No contacts file found at {normalized_path} or {raw_path}")
        return []

    print(f"[import_contacts] Loading from {source}")
    contacts = []
    for line in open(source, "r"):
        line = line.strip()
        if line:
            contacts.append(json.loads(line))
    return contacts


def run() -> int:
    """Import contacts into Chatwoot. Returns count of records in uploaded CSV."""
    contacts = _load_contacts()
    if not contacts:
        print("[import_contacts] No contacts to import")
        return 0

    # Filter: must have at least a valid phone or an email
    importable = []
    skipped = 0
    for c in contacts:
        has_phone = bool(c.get("phone_normalized"))
        has_email = bool(c.get("email"))
        if has_phone or has_email:
            importable.append(c)
        else:
            skipped += 1

    print(f"[import_contacts] {len(importable)} importable, {skipped} skipped (no phone or email)")

    if not importable:
        return 0

    # Build CSV
    csv_content = _build_csv(importable)

    # Save CSV locally for audit
    _OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    csv_path = _OUTPUT_DIR / "contacts_import.csv"
    with open(csv_path, "w") as f:
        f.write(csv_content)
    print(f"[import_contacts] CSV saved to {csv_path} ({len(importable)} rows)")

    # Upload via Chatwoot CSV import API
    csv_bytes = csv_content.encode("utf-8")
    files = {"import_file": ("contacts.csv", csv_bytes, "text/csv")}

    print("[import_contacts] Uploading to Chatwoot...")
    resp = client.post_multipart("/contacts/import", files=files)

    if resp.status_code in (200, 201):
        print(f"[import_contacts] Upload OK: {resp.status_code}")
        try:
            body = resp.json()
            print(f"[import_contacts] Response: {json.dumps(body, indent=2)}")
        except Exception:
            print(f"[import_contacts] Response text: {resp.text[:500]}")
    else:
        print(f"[import_contacts] Upload FAILED: {resp.status_code}")
        print(f"[import_contacts] Response: {resp.text[:500]}")

    # Save import log
    log_path = _OUTPUT_DIR / "contacts_import_log.json"
    with open(log_path, "w") as f:
        json.dump(
            {
                "total_source": len(contacts),
                "importable": len(importable),
                "skipped_no_identifier": skipped,
                "http_status": resp.status_code,
                "csv_file": str(csv_path),
            },
            f,
            indent=2,
        )

    return len(importable)


if __name__ == "__main__":
    count = run()
    print(f"\n[import_contacts] Done. {count} contacts submitted.")
