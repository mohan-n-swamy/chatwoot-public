"""Map Freshdesk canned responses to Chatwoot format.

Chatwoot canned responses need:
  - short_code: a slash-command trigger (e.g., "greeting")
  - content: the response body text

Shortcode generation from title:
  - Lowercase, replace spaces with underscores
  - Strip non-alphanumeric (except underscore)
  - Truncate to 50 chars
  - Deduplicate with numeric suffix if needed

HTML content is stripped to plain text (Chatwoot canned responses
support markdown but not raw HTML).
"""

from __future__ import annotations

import html
import json
import re
from pathlib import Path


def _strip_html(raw: str) -> str:
    """Remove HTML tags and decode entities. Keep line breaks."""
    # Replace <br>, <p>, </p> with newlines
    text = re.sub(r"<br\s*/?>", "\n", raw, flags=re.IGNORECASE)
    text = re.sub(r"</?p\s*>", "\n", text, flags=re.IGNORECASE)
    # Remove all other tags
    text = re.sub(r"<[^>]+>", "", text)
    # Decode HTML entities
    text = html.unescape(text)
    # Collapse multiple newlines
    text = re.sub(r"\n{3,}", "\n\n", text)
    return text.strip()


def _make_shortcode(title: str, seen: set[str]) -> str:
    """Generate a unique shortcode from a canned response title."""
    code = title.lower()
    code = code.replace(" ", "_").replace("-", "_")
    code = re.sub(r"[^a-z0-9_]", "", code)
    code = re.sub(r"_+", "_", code)
    code = code.strip("_")
    code = code[:50]

    if not code:
        code = "response"

    # Deduplicate
    base = code
    counter = 1
    while code in seen:
        code = f"{base}_{counter}"
        counter += 1

    seen.add(code)
    return code


def run(input_dir: Path, output_dir: Path) -> dict:
    """Read canned responses NDJSON, write Chatwoot canned responses JSON."""
    input_file = input_dir / "freshdesk_canned_responses.ndjson"
    output_file = output_dir / "canned_responses.json"

    if not input_file.exists():
        print(f"[map_canned_responses] SKIP: {input_file} not found")
        return {"total": 0, "mapped": 0}

    total = 0
    responses: list[dict] = []
    seen_codes: set[str] = set()

    with open(input_file, "r") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            record = json.loads(line)
            total += 1

            title = record.get("title") or record.get("name") or f"response_{total}"
            content_html = record.get("content") or record.get("content_html") or ""
            content = _strip_html(content_html) if "<" in content_html else content_html

            if not content:
                continue

            shortcode = _make_shortcode(title, seen_codes)

            responses.append(
                {
                    "short_code": shortcode,
                    "content": content,
                    "freshdesk_id": record.get("id"),
                    "freshdesk_title": title,
                }
            )

    with open(output_file, "w") as f:
        json.dump(responses, f, indent=2)

    stats = {"total": total, "mapped": len(responses)}
    print(f"[map_canned_responses] {stats}")
    return stats


if __name__ == "__main__":
    base = Path(__file__).resolve().parent.parent / "output"
    out = base / "transformed"
    out.mkdir(parents=True, exist_ok=True)
    run(base, out)
