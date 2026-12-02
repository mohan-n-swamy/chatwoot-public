"""
Export knowledge base articles from Freshdesk (Solutions).

3-level hierarchy: categories -> folders -> articles.

APIs:
  - GET /api/v2/solutions/categories
  - GET /api/v2/solutions/categories/{id}/folders
  - GET /api/v2/solutions/folders/{id}/articles
Auth: Basic (API key as username, 'X' as password)
Output: output/freshdesk_kb_articles.ndjson

Each article record is enriched with category_id, category_name,
folder_id, and folder_name for easier downstream mapping.
"""

import json
import sys

from config import ensure_output_dir, validate_freshdesk
from rate_limiter import freshdesk_get

PER_PAGE = 100


def _paginate(endpoint: str, entity_name: str) -> list[dict]:
    """Paginate a Freshdesk endpoint and return all records."""
    results = []
    page = 1

    while True:
        try:
            resp = freshdesk_get(endpoint, params={"per_page": PER_PAGE, "page": page})
            items = resp.json()
        except Exception as e:
            print(
                f"  Error fetching {entity_name} page {page}: {e}",
                file=sys.stderr,
            )
            break

        if not items:
            break

        results.extend(items)
        if len(items) < PER_PAGE:
            break
        page += 1

    return results


def export() -> int:
    """Export all Freshdesk KB articles with category/folder context. Returns article count."""
    validate_freshdesk()
    out_path = ensure_output_dir() / "freshdesk_kb_articles.ndjson"
    total = 0

    # Step 1: Get all categories
    categories = _paginate("/solutions/categories", "categories")
    print(f"  Found {len(categories)} KB categories", file=sys.stderr)

    with open(out_path, "w") as f:
        for cat in categories:
            cat_id = cat["id"]
            cat_name = cat.get("name", "")

            # Step 2: Get folders in this category
            folders = _paginate(
                f"/solutions/categories/{cat_id}/folders",
                f"folders in '{cat_name}'",
            )
            print(
                f"  Category '{cat_name}': {len(folders)} folders",
                file=sys.stderr,
            )

            for folder in folders:
                folder_id = folder["id"]
                folder_name = folder.get("name", "")

                # Step 3: Get articles in this folder
                articles = _paginate(
                    f"/solutions/folders/{folder_id}/articles",
                    f"articles in '{folder_name}'",
                )

                for article in articles:
                    article["_category_id"] = cat_id
                    article["_category_name"] = cat_name
                    article["_folder_id"] = folder_id
                    article["_folder_name"] = folder_name
                    f.write(json.dumps(article, default=str) + "\n")
                    total += 1

                if articles:
                    print(
                        f"    Folder '{folder_name}': {len(articles)} articles",
                        file=sys.stderr,
                    )

    print(
        f"  KB articles complete: {total} records -> {out_path}",
        file=sys.stderr,
    )
    return total


if __name__ == "__main__":
    count = export()
    print(f"Exported {count} KB articles")
