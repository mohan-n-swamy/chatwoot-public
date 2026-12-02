"""India-specific E.164 phone number normalization.

Rules:
  1. Strip whitespace, hyphens, parens, dots, plus signs
  2. Strip leading 00 or single leading 0
  3. 10 digits starting with 6-9 -> prepend +91
  4. 12 digits starting with 91 + [6-9] -> prepend +
  5. Validate final form: +91[6-9]XXXXXXXXX (13 chars)
  6. Return None if invalid
"""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Optional


# Characters to strip before any logic
_STRIP_CHARS = re.compile(r"[\s\-\(\)\.\+]")

# Valid Indian mobile: +91 followed by 6-9 then 9 digits
_VALID_MOBILE = re.compile(r"^\+91[6-9]\d{9}$")


def normalize(raw: Optional[str]) -> Optional[str]:
    """Normalize a raw phone string to E.164 Indian mobile or None."""
    if not raw:
        return None

    digits = _STRIP_CHARS.sub("", raw)

    # Strip leading 00 (international dialing prefix)
    if digits.startswith("00"):
        digits = digits[2:]

    # Strip single leading 0 (domestic trunk prefix)
    if digits.startswith("0") and not digits.startswith("091"):
        digits = digits[1:]

    # 10 digits starting with 6-9 -> Indian mobile
    if len(digits) == 10 and digits[0] in "6789":
        candidate = f"+91{digits}"
    # 12 digits starting with 91 -> already has country code
    elif len(digits) == 12 and digits.startswith("91") and digits[2] in "6789":
        candidate = f"+{digits}"
    # 11 digits starting with 91 is ambiguous but common typo (missing digit)
    else:
        candidate = f"+{digits}" if digits else None

    if candidate and _VALID_MOBILE.match(candidate):
        return candidate
    return None


def run(input_dir: Path, output_dir: Path) -> dict:
    """Normalize phone numbers on all contacts. Write updated NDJSON.

    Returns stats dict with counts.
    """
    input_file = input_dir / "freshdesk_contacts.ndjson"
    output_file = output_dir / "contacts_phones_normalized.ndjson"

    if not input_file.exists():
        print(f"[normalize_phones] SKIP: {input_file} not found")
        return {"total": 0, "valid": 0, "invalid": 0}

    total = 0
    valid = 0
    invalid = 0

    with open(input_file, "r") as fin, open(output_file, "w") as fout:
        for line in fin:
            line = line.strip()
            if not line:
                continue
            record = json.loads(line)
            total += 1

            raw_phone = record.get("phone") or record.get("mobile")
            normalized = normalize(raw_phone)

            record["phone_normalized"] = normalized
            record["phone_original"] = raw_phone

            if normalized:
                valid += 1
            else:
                invalid += 1

            fout.write(json.dumps(record) + "\n")

    stats = {"total": total, "valid": valid, "invalid": invalid}
    print(f"[normalize_phones] {stats}")
    return stats


if __name__ == "__main__":
    base = Path(__file__).resolve().parent.parent / "output"
    out = base / "transformed"
    out.mkdir(parents=True, exist_ok=True)
    run(base, out)
