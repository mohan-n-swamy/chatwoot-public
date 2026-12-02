# Spec: Data Migration -- Freshworks to Chatwoot

## Goal

Build Python scripts to export data from Freshdesk + Freshchat, transform it, and import into Chatwoot Community Edition via its Application API. Every script is idempotent, rate-limit-aware, and logs failures to CSV without aborting.

## Context

- Source: Freshdesk (ticketing, KB, automations) + Freshchat (WhatsApp messaging, contacts)
- Target: Chatwoot Community Edition (self-hosted)
- Scale: ~500K contacts, ~100 canned responses, ~30 macros, ~200 KB articles, ~50 labels
- Historical conversations: ~1M+ (optional import, not in scope for this spec's MVP)
- Language: Python 3.12+
- Dependencies: `requests`, `ndjson`, `html2text`, `phonenumbers` (or manual regex), `pytest`
- All scripts run from a dev machine or CI. They connect to Freshdesk/Freshchat APIs over the internet and to Chatwoot API on the target instance.

## Authentication

| System | Method | Details |
|--------|--------|---------|
| Freshdesk | HTTP Basic Auth | Username = API key, Password = literal string `X` |
| Freshchat | Bearer token | `Authorization: Bearer <token>` header |
| Chatwoot | API access token | `api_access_token` header or query param |

Credentials come from environment variables. Never hardcoded.

```
FRESHDESK_DOMAIN=NorthstarOps.freshdesk.com
FRESHDESK_API_KEY=your-api-key
FRESHCHAT_DOMAIN=NorthstarOps.freshchat.com
FRESHCHAT_TOKEN=your-bearer-token
CHATWOOT_API_URL=https://support.example.org
CHATWOOT_API_TOKEN=your-chatwoot-token
CHATWOOT_ACCOUNT_ID=1
```

## Directory Structure

```
tools/
├── freshworks-export/
│   ├── __init__.py
│   ├── config.py                     # Loads env vars, sets defaults
│   ├── rate_limiter.py               # Shared rate limiter with exponential backoff
│   ├── export_contacts.py            # Freshdesk contacts
│   ├── export_agents.py              # Freshdesk agents
│   ├── export_groups.py              # Freshdesk groups
│   ├── export_canned_responses.py    # Freshdesk canned responses
│   ├── export_ticket_fields.py       # Freshdesk custom ticket fields
│   ├── export_scenario_automations.py # Freshdesk scenario automations (macros)
│   ├── export_automations.py         # Freshdesk Dispatchr + Observer rules
│   ├── export_solutions.py           # Freshdesk KB (categories -> folders -> articles)
│   ├── export_tags.py                # Freshdesk tags
│   ├── export_fc_users.py            # Freshchat users (contacts)
│   ├── run_full_export.py            # Orchestrator: runs all exports, writes manifest.json
│   ├── transforms/
│   │   ├── __init__.py
│   │   ├── dedup_contacts.py         # Merge FD contacts + FC users, deduplicate by phone
│   │   ├── normalize_phones.py       # Phone normalization module (used by dedup)
│   │   ├── map_canned_responses.py   # FD canned responses -> Chatwoot format
│   │   ├── map_macros.py             # FD scenario automations -> Chatwoot macros
│   │   ├── map_automations.py        # FD Dispatchr/Observer -> Chatwoot automation rules
│   │   ├── map_custom_attributes.py  # FD ticket fields -> Chatwoot custom attribute defs
│   │   ├── convert_kb_html.py        # FD KB article HTML -> markdown
│   │   ├── map_labels.py             # FD tags -> Chatwoot labels
│   │   └── run_all_transforms.py     # Orchestrator: runs all transforms
│   ├── output/                       # NDJSON/CSV output from exports (gitignored)
│   └── requirements.txt
│
├── chatwoot-import/
│   ├── __init__.py
│   ├── config.py                     # Loads env vars
│   ├── api_client.py                 # Chatwoot API client with retry + rate limiting
│   ├── import_custom_attributes.py   # Import custom attribute definitions
│   ├── import_labels.py              # Import labels
│   ├── import_contacts.py            # Import contacts via CSV upload
│   ├── import_canned_responses.py    # Import canned responses
│   ├── import_macros.py              # Import macros
│   ├── import_automation_rules.py    # Import automation rules (Dispatchr + Observer)
│   ├── import_kb_articles.py         # Import KB articles to Help Center
│   ├── run_full_import.py            # Orchestrator: runs all imports in order
│   ├── validators/
│   │   ├── __init__.py
│   │   ├── count_reconciliation.py   # Compare export manifest counts vs Chatwoot counts
│   │   ├── spot_check.py             # Random sample field-level verification
│   │   ├── phone_normalization.py    # Phone format issue summary
│   │   ├── missing_data.py           # What could not be imported and why
│   │   └── run_all_validators.py     # Orchestrator: runs all validators
│   ├── output/                       # Import audit logs, error CSVs (gitignored)
│   └── requirements.txt
│
└── tests/
    ├── __init__.py
    ├── test_normalize_phones.py      # Phone normalization edge cases
    ├── test_dedup_contacts.py        # Contact dedup logic
    ├── test_map_macros.py            # Macro action mapping
    ├── test_map_canned_responses.py  # Canned response shortcode generation
    ├── test_map_labels.py            # Label name normalization
    ├── test_convert_kb_html.py       # HTML -> markdown conversion
    ├── test_rate_limiter.py          # Rate limiter backoff behavior
    └── conftest.py                   # Shared fixtures
```

## File Specifications

### `tools/freshworks-export/rate_limiter.py`

Shared HTTP client wrapper with rate limiting. Used by all export scripts.

```python
class RateLimiter:
    def __init__(self, max_retries: int = 5, initial_backoff: float = 60.0, max_backoff: float = 300.0):
        ...

    def request(self, method: str, url: str, **kwargs) -> requests.Response:
        """Make an HTTP request with automatic retry on 429."""
        for attempt in range(self.max_retries):
            response = requests.request(method, url, **kwargs)
            if response.status_code == 429:
                wait = float(response.headers.get("Retry-After", self.current_backoff))
                logger.warning(f"Rate limited on {url}. Waiting {wait}s (attempt {attempt + 1}/{self.max_retries})")
                time.sleep(wait)
                self.current_backoff = min(self.current_backoff * 2, self.max_backoff)
                continue
            response.raise_for_status()
            self.current_backoff = self.initial_backoff  # reset on success
            return response
        raise RateLimitExhausted(f"Rate limit retries exhausted for {url}")
```

Requirements:
- Respect `Retry-After` header if present.
- Exponential backoff: 60s initial, 2x multiplier, 300s max.
- Reset backoff on successful request.
- Log every retry with timestamp, URL, attempt number.

### Export Scripts (all in `tools/freshworks-export/`)

Every export script follows this pattern:

1. Authenticate using env vars from `config.py`.
2. Paginate through the API endpoint (Freshdesk: follow `Link` header, 100 per page).
3. Write each record as one JSON line to an NDJSON output file.
4. Log: timestamp, endpoint, page number, HTTP status, record count per page.
5. At completion: print total record count.

#### `export_contacts.py`

- Endpoint: `GET /api/v2/contacts?per_page=100&page=N`
- Filter: `deleted=false`
- Include: `custom_fields`
- Output: `output/freshdesk_contacts.ndjson`

#### `export_agents.py`

- Endpoint: `GET /api/v2/agents`
- Output: `output/freshdesk_agents.ndjson`
- Small set (~30 records), likely single page.

#### `export_groups.py`

- Endpoint: `GET /api/v2/groups`
- Output: `output/freshdesk_groups.ndjson`
- Small set (~8 records).

#### `export_canned_responses.py`

- Endpoint: `GET /api/v2/canned_responses`
- Output: `output/freshdesk_canned_responses.ndjson`
- Content is HTML. Raw export -- transform step handles conversion.

#### `export_ticket_fields.py`

- Endpoint: `GET /api/v2/ticket_fields`
- Output: `output/freshdesk_ticket_fields.ndjson`
- Captures field definitions AND dropdown choice values.

#### `export_scenario_automations.py`

- Endpoint: `GET /api/v2/scenario_automations`
- Output: `output/freshdesk_scenario_automations.ndjson`
- These become Chatwoot macros.

#### `export_automations.py`

- Exports three types:
  - Dispatchr: `GET /api/v2/automations/1/rules` -> `output/freshdesk_dispatchr_rules.ndjson`
  - Observer: `GET /api/v2/automations/3/rules` -> `output/freshdesk_observer_rules.ndjson`
  - Supervisor: `GET /api/v2/automations/2/rules` -> `output/freshdesk_supervisor_rules.ndjson`

#### `export_solutions.py`

- Three-level walk: categories -> folders -> articles
  - `GET /api/v2/solutions/categories`
  - `GET /api/v2/solutions/categories/:id/folders`
  - `GET /api/v2/solutions/folders/:id/articles`
- Output: `output/freshdesk_kb_categories.ndjson`, `output/freshdesk_kb_folders.ndjson`, `output/freshdesk_kb_articles.ndjson`
- Article body is HTML.

#### `export_tags.py`

- Endpoint: `GET /api/v2/admin/tags` (may be undocumented -- fall back to scanning tickets if unavailable)
- Output: `output/freshdesk_tags.ndjson`

#### `export_fc_users.py`

- Endpoint: `GET /v2/users` (Freshchat API, paginated)
- Auth: Bearer token
- Output: `output/freshchat_users.ndjson`
- Gotcha: single end-user can have multiple `user_id`s across conversations. Export all; dedup in transform.

#### `run_full_export.py`

- Runs all export scripts in sequence.
- Generates `output/manifest.json` at completion:

```json
{
  "snapshot_id": "snapshot-1",
  "started_at": "ISO timestamp",
  "completed_at": "ISO timestamp",
  "row_counts": {
    "freshdesk_contacts": 523847,
    "freshdesk_agents": 32,
    "freshdesk_groups": 8,
    "freshdesk_ticket_fields": 24,
    "freshdesk_canned_responses": 97,
    "freshdesk_scenario_automations": 28,
    "freshdesk_dispatchr_rules": 14,
    "freshdesk_observer_rules": 11,
    "freshdesk_supervisor_rules": 9,
    "freshdesk_kb_articles": 187,
    "freshdesk_tags": 48,
    "freshchat_users": 612340
  },
  "errors": []
}
```

### Transform Scripts (all in `tools/freshworks-export/transforms/`)

#### `normalize_phones.py`

Phone normalization module. Used by `dedup_contacts.py` and validators.

Normalization rules (India-specific):

| Input | Normalized E.164 |
|-------|-------------------|
| `+919876543210` | `+919876543210` (already correct) |
| `919876543210` | `+919876543210` (prepend `+`) |
| `09876543210` | `+919876543210` (strip leading `0`, prepend `+91`) |
| `9876543210` | `+919876543210` (prepend `+91`) |
| `+91-98765-43210` | `+919876543210` (strip hyphens) |
| `0091 9876543210` | `+919876543210` (strip `00` prefix, spaces) |
| `91 9876 543 210` | `+919876543210` (strip spaces, prepend `+`) |

Implementation:

```python
def normalize_phone(raw: str) -> str | None:
    """Normalize an Indian phone number to E.164 format (+91XXXXXXXXXX).

    Returns None if the input cannot be normalized to a valid phone.
    Non-Indian numbers are preserved with + prefix.
    """
    # 1. Strip whitespace, hyphens, parentheses, dots
    # 2. Strip leading 00 (international prefix)
    # 3. Strip leading 0 (trunk prefix)
    # 4. If starts with 91 and remaining is 10 digits starting with 6-9: prepend +
    # 5. If 10 digits starting with 6-9: prepend +91
    # 6. Validate final format: ^\+91[6-9]\d{9}$
    # 7. Non-matching but plausible international: prepend + if missing
    # 8. Return None if nothing works
```

Validation regex: `^\+91[6-9]\d{9}$` for Indian mobile. Accept landlines `^\+91[1-5]\d{9,10}$` but flag them. Non-Indian numbers preserved with `+` prefix.

#### `dedup_contacts.py`

Merges Freshdesk contacts + Freshchat users, deduplicates by normalized phone.

Input files:
- `output/freshdesk_contacts.ndjson`
- `output/freshchat_users.ndjson`

Logic:
1. Load all FD contacts into dict keyed by normalized phone.
2. Load all FC users. For each, normalize phone and check dict:
   - Phone exists: merge. FD record is primary (richer metadata). FC supplements with `freshchat_user_id`.
   - Phone is new: add as new contact.
3. Contacts with no phone: keep if they have email. Drop if neither phone nor email.

Merge field priority:

| Field | Priority |
|-------|----------|
| `name` | FD > FC |
| `email` | FD > FC |
| `phone_number` | Normalized E.164 |
| `custom_attributes` | Merge both. FC properties prefixed with `fc_` to avoid key collision. |
| `additional_attributes.freshdesk_contact_id` | From FD |
| `additional_attributes.freshchat_user_id` | From FC |

Output: `output/contacts_merged.csv` in Chatwoot CSV import format:
- Columns: `name`, `email`, `phone_number`, `identifier`, `custom_attributes`
- `custom_attributes` column is a JSON string.
- `identifier` is `freshdesk_contact_{id}` for traceability.

#### `map_canned_responses.py`

Input: `output/freshdesk_canned_responses.ndjson`
Output: `output/canned_responses.ndjson`

Mapping:

| Freshdesk field | Chatwoot field | Transform |
|----------------|---------------|-----------|
| `title` | `short_code` | Lowercase, replace spaces with `_`, strip special chars, max 50 chars |
| `content` (HTML) | `content` (text) | Strip HTML via `html2text`. If folder exists, prefix short_code with folder name. |

Deduplicate by `short_code` -- if FD and FC have the same effective shortcode, keep the one with richer content.

#### `map_macros.py`

Input: `output/freshdesk_scenario_automations.ndjson`
Output: `output/macros.ndjson` + `output/macro_unmapped_actions.csv`

Freshdesk scenario automation action -> Chatwoot macro action mapping:

| Freshdesk action | Chatwoot action | Notes |
|-----------------|----------------|-------|
| `set_type` (status 2/3/4/5) | `assign_status` | 2=open, 3=pending, 4=resolved, 5=closed -> open/pending/resolved |
| `set_type` (priority 1/2/3/4) | `assign_priority` | 1=low, 2=medium, 3=high, 4=urgent -> same |
| `set_type` (group_id N) | `assign_team` | Requires FD group -> CW team lookup table |
| `set_type` (responder_id N) | `assign_agent` | Requires FD agent -> CW user lookup by email |
| `add_tag` | `add_label` | Direct name mapping |
| `remove_tag` | `remove_label` | Direct |
| `add_note` (private: true) | `send_message` (activity) | Private note |
| `add_note` (private: false) | `send_message` (outgoing) | Public reply |
| `set_type` (field: type) | NO EQUIVALENT | Log to unmapped CSV |
| `set_type` (field: product_id) | NO EQUIVALENT | Log to unmapped CSV |
| `delete_ticket` | NO EQUIVALENT | Log to unmapped CSV |
| `add_watcher` | NO EQUIVALENT | Log to unmapped CSV |
| `trigger_webhook` | NO EQUIVALENT | Log to unmapped CSV |
| `set_type` (due_by / fr_due_by) | NO EQUIVALENT | Maps to SLA, log to unmapped CSV |

The script needs two lookup tables passed as arguments or loaded from files:
- `group_mapping.json`: `{ "freshdesk_group_id": chatwoot_team_id, ... }`
- `agent_mapping.json`: `{ "freshdesk_agent_id": chatwoot_user_id, ... }` (built from matching by email)

`macro_unmapped_actions.csv` columns: `macro_name`, `action_type`, `action_field`, `action_value`, `reason`

#### `map_automations.py`

Input: `output/freshdesk_dispatchr_rules.ndjson`, `output/freshdesk_observer_rules.ndjson`
Output: `output/automation_rules.ndjson` + `output/automation_unmapped.csv`

Dispatchr (creation-time) -> Chatwoot `conversation_created` event.
Observer (update-time) -> Chatwoot `conversation_updated` event.

Condition mapping:

| Freshdesk condition | Chatwoot condition |
|--------------------|-------------------|
| Subject contains X | `content` contains X |
| Source is email/phone | `inbox_id` equals N |
| Priority is X | `priority` equals X |
| Group is X | `team_id` equals X |
| Tag includes X | `labels` includes X |
| Status changed from X to Y | `status` changes_to Y |
| Agent changed | `assignee_id` changed |

Action mapping: same as macro mapping table above.

Supervisor rules (`freshdesk_supervisor_rules.ndjson`) are NOT auto-mapped. Instead, generate a triage CSV: `output/supervisor_rule_triage.csv` with columns: `rule_name`, `conditions`, `actions`, `can_use_chatwoot_native`, `needs_overlay_sidecar`, `notes`. Mohan reviews this manually.

#### `map_custom_attributes.py`

Input: `output/freshdesk_ticket_fields.ndjson`
Output: `output/custom_attribute_definitions.ndjson`

| Freshdesk type | Chatwoot display_type |
|---------------|----------------------|
| `custom_text` | `text` |
| `custom_paragraph` | `text` |
| `custom_number` | `number` |
| `custom_checkbox` | `checkbox` |
| `custom_dropdown` | `list` |
| `custom_date` | `date` |
| `custom_url` | `link` |
| `custom_decimal` | `number` |
| `nested_field` | `list` (flattened, logged for review) |

Scope: FD ticket fields -> `attribute_model: conversation_attribute`.

#### `convert_kb_html.py`

Input: `output/freshdesk_kb_articles.ndjson`
Output: `output/kb_articles.ndjson`

For each article:
1. Convert HTML body to markdown using `html2text`.
2. Preserve: title, description, status (published/draft), tags.
3. Strip Freshdesk-specific inline CSS and widget embeds.
4. Category mapping: flatten Freshdesk 3-level (category -> folder -> article) to Chatwoot 2-level (category -> article). Format category as `"CategoryName - FolderName"`.

#### `map_labels.py`

Input: `output/freshdesk_tags.ndjson`
Output: `output/labels.ndjson`

Transform: `Tag Name With Spaces` -> `tag_name_with_spaces` (lowercase, spaces to underscores, strip non-alphanumeric except underscore).

### Import Scripts (all in `tools/chatwoot-import/`)

#### `api_client.py`

Chatwoot API client with retry and rate limiting.

```python
class ChatwootClient:
    def __init__(self, base_url: str, token: str, account_id: int, requests_per_minute: int = 60):
        ...

    def get(self, path: str, **kwargs) -> dict:
        """GET with retry."""

    def post(self, path: str, data: dict, **kwargs) -> dict:
        """POST with retry."""

    def patch(self, path: str, data: dict, **kwargs) -> dict:
        """PATCH with retry."""

    def upload_csv(self, path: str, filepath: str) -> dict:
        """Upload CSV file (for contact import)."""
```

- Rate limiting: start at 60 req/min, increase to 120 if no 429s after 100 requests.
- Retry on 429 and 5xx with exponential backoff.
- All requests include `api_access_token` header.
- Every request logged: method, path, status, duration.

#### Import sequence (MUST be followed -- referential integrity)

```
1. import_custom_attributes.py   # Must exist before contacts reference them
2. import_labels.py              # Or auto-created on first use
3. import_contacts.py            # Bulk CSV upload, largest entity
4. import_canned_responses.py
5. import_macros.py
6. import_automation_rules.py
7. import_kb_articles.py
```

#### `import_custom_attributes.py`

- Endpoint: `POST /api/v1/accounts/:id/custom_attribute_definitions`
- Input: `output/custom_attribute_definitions.ndjson`
- One request per definition. Small count (~25).
- Idempotency: search by `attribute_key` first. If exists, PATCH. If not, POST.

#### `import_labels.py`

- Endpoint: `POST /api/v1/accounts/:id/labels`
- Input: `output/labels.ndjson`
- Idempotency: search by name. Skip if exists.

#### `import_contacts.py`

- Endpoint: `POST /api/v1/accounts/:id/contacts/import` (CSV upload)
- Input: `output/contacts_merged.csv`
- Batch in chunks of 10,000 rows if CSV is large.
- Chatwoot processes CSV import async via Sidekiq `ContactImportJob`. The script should poll or wait for completion before returning.
- Idempotency: Chatwoot deduplicates contacts by phone number on import.

#### `import_canned_responses.py`

- Endpoint: `POST /api/v1/accounts/:id/canned_responses`
- Input: `output/canned_responses.ndjson`
- Idempotency: search by `short_code`. If exists, PATCH. If not, POST.

#### `import_macros.py`

- Endpoint: `POST /api/v1/accounts/:id/macros`
- Input: `output/macros.ndjson`
- Idempotency: search by name. If exists, PATCH. If not, POST.
- Log unmapped actions from `macro_unmapped_actions.csv` as warnings.

#### `import_automation_rules.py`

- Endpoint: `POST /api/v1/accounts/:id/automation_rules`
- Input: `output/automation_rules.ndjson`
- Dispatchr + Observer rules only. Supervisor rules are handled separately by overlay.
- Idempotency: search by name. If exists, PATCH. If not, POST.

#### `import_kb_articles.py`

- Endpoint: `POST /api/v1/portals/:slug/categories/:id/articles`
- Input: `output/kb_articles.ndjson`
- Prerequisites: portal and categories must be created first (manual or separate script).
- Idempotency: search by title within category. If exists, PATCH. If not, POST.

#### `run_full_import.py`

- Runs all import scripts in the sequence above.
- Prints summary after each step: `Total: N, Success: M, Failures: K, Skipped: J`.
- After all imports complete, runs `validators/run_all_validators.py`.

### Idempotency Strategy

Every import script implements upsert logic:

1. Before creating a record, search Chatwoot for an existing match:
   - Contacts: phone number
   - Canned responses: `short_code`
   - Macros: `name`
   - Custom attributes: `attribute_key`
   - KB articles: `title` within category
   - Labels: `title`
   - Automation rules: `name`
2. If found: PATCH (update).
3. If not found: POST (create).
4. Every operation logged to `output/migration_audit.ndjson`:

```json
{
  "timestamp": "2026-04-14T10:23:45+05:30",
  "entity": "contact",
  "source_id": "freshdesk_contact_12345",
  "chatwoot_id": 67890,
  "operation": "create",
  "status": "success"
}
```

### Error Handling

- NEVER abort on individual record failure. Log and continue.
- Failed records: `output/import_errors.csv` with columns: `entity_type`, `source_id`, `error_message`, `http_status`, `request_body`, `timestamp`.
- HTTP 429: retry with backoff (not logged as failure until retries exhausted).
- HTTP 422: log as failure. Common causes: duplicate phone, missing required field, invalid custom attribute.
- After each import run, print: `Total: N, Success: M, Failures: K, Skipped (already exists): J`.

### Validators (all in `tools/chatwoot-import/validators/`)

#### `count_reconciliation.py`

Compare export manifest counts vs Chatwoot API counts.

| Entity | Export source | Chatwoot source | Acceptable delta |
|--------|-------------|-----------------|-----------------|
| Contacts | manifest.json (FD + FC after dedup) | `GET /contacts?page=1` -> `meta.total_count` | +/- 1% |
| Canned responses | manifest.json | `GET /canned_responses` count | Exact |
| Macros | manifest.json minus unmapped | `GET /macros` count | Exact |
| Custom attributes | transform output count | `GET /custom_attribute_definitions` count | Exact |
| KB articles | manifest.json | Portal article count | Exact |
| Labels | transform output count | `GET /labels` count | Exact |
| Automation rules | transform output count | `GET /automation_rules` count | Exact |

Output: `output/count_reconciliation.json` with pass/fail per entity.

#### `spot_check.py`

Random sample verification, field-by-field.

| Entity | Sample size | Fields verified | Pass criteria |
|--------|-------------|-----------------|---------------|
| Contacts | 50 | name, phone, email, custom_attributes | All match. Phone in E.164. |
| Canned responses | 20 | short_code, content (first 200 chars) | All match. |
| Macros | 10 | name, action count, first action type | All match. |
| KB articles | 10 | title, body (first 500 chars) | Title exact. Body >90% similar. |
| Automation rules | 5 | name, event, condition count | All match. |

Output: `output/spot_check_report.json` with per-record pass/fail.

#### `phone_normalization.py`

Summary of phone format issues from the dedup transform.

Reports: total contacts processed, unique after dedup, duplicates merged, format corrections applied, contacts with no phone (email only), contacts dropped (no phone or email), phones failing E.164 validation, non-Indian numbers preserved.

Output: `output/phone_normalization_report.json`

#### `missing_data.py`

Documents what existed in Freshworks but could not be imported.

Categories: unmapped macro actions, nested dropdown fields (flattened), supervisor rules needing overlay sidecar, CSAT historical responses, ticket templates, custom objects, companies (B2C, skipped).

Output: `output/missing_data_report.json`

#### `run_all_validators.py`

Runs all four validators. Prints overall pass/fail summary:

```
=== Data Migration Validation Report ===
Snapshot: snapshot-1
Count reconciliation:     PASS (7/7 entities)
Spot checks:              PASS (95/95 records)
Phone normalization:      PASS (523847 processed, 412 corrections, 0 failures)
Missing data:             INFO (23 unmapped macro actions, 4 nested fields)
Overall: PASS
```

## Tests

All in `tools/tests/`. Run with `pytest`.

### `test_normalize_phones.py`

Test every row in the normalization table above plus edge cases:

```python
@pytest.mark.parametrize("raw,expected", [
    ("+919876543210", "+919876543210"),
    ("919876543210", "+919876543210"),
    ("09876543210", "+919876543210"),
    ("9876543210", "+919876543210"),
    ("+91-98765-43210", "+919876543210"),
    ("0091 9876543210", "+919876543210"),
    ("91 9876 543 210", "+919876543210"),
    # Edge cases
    ("", None),                        # empty
    ("abc", None),                     # non-numeric
    ("12345", None),                   # too short
    ("1234567890123456", None),        # too long
    ("+14155551234", "+14155551234"),   # US number preserved
    ("+919123456789", "+919123456789"), # starts with 9 (valid)
    ("+915123456789", "+915123456789"), # starts with 5 (landline, accepted)
    ("+912123456789", "+912123456789"), # starts with 2 (landline, accepted)
])
def test_normalize_phone(raw, expected):
    assert normalize_phone(raw) == expected
```

### `test_dedup_contacts.py`

- Two contacts same phone different sources -> merged correctly, FD fields take priority.
- Contact in FC only -> added as new.
- Contact with no phone but has email -> kept.
- Contact with no phone and no email -> dropped.
- FC custom attributes prefixed with `fc_`.

### `test_map_macros.py`

- Status mapping: FD 2/3/4/5 -> CW open/pending/resolved/resolved.
- Priority mapping: 1/2/3/4 -> low/medium/high/urgent.
- Tag -> label name mapping.
- Unmappable action logged to CSV, not silently dropped.
- Macro with all unmappable actions -> still logged, with empty actions array.

### `test_map_canned_responses.py`

- `"Hello World"` -> `"hello_world"` short_code.
- Special chars stripped: `"Q&A: What?"` -> `"qa_what"`.
- Max 50 chars enforced.
- HTML content stripped to text.
- Duplicate short_codes resolved (keep richer content).

### `test_map_labels.py`

- `"Tag Name With Spaces"` -> `"tag_name_with_spaces"`.
- Special chars: `"Priority: High!"` -> `"priority_high"`.

### `test_convert_kb_html.py`

- Simple HTML -> markdown.
- Inline CSS stripped.
- Freshdesk widget embeds removed.
- Links preserved.
- Images preserved as markdown `![]()`.

### `test_rate_limiter.py`

- 429 response triggers retry with backoff.
- Backoff doubles each retry.
- Backoff capped at max_backoff.
- Success resets backoff.
- Exhausted retries raises `RateLimitExhausted`.

## Requirements Files

### `tools/freshworks-export/requirements.txt`

```
requests>=2.31.0
ndjson>=0.3.1
html2text>=2024.2.26
python-dotenv>=1.0.0
```

### `tools/chatwoot-import/requirements.txt`

```
requests>=2.31.0
ndjson>=0.3.1
python-dotenv>=1.0.0
```

### `tools/tests/` uses project-level pytest:

```
pytest>=8.0.0
pytest-cov>=4.1.0
responses>=0.25.0  # for mocking HTTP requests in rate limiter tests
```

## Definition of Done

1. All files in the directory structure above exist.
2. `pytest tools/tests/` passes with all tests green.
3. `export_contacts.py` successfully exports contacts from a Freshdesk sandbox (or test account) to NDJSON.
4. `normalize_phones.py` passes all parametrized test cases.
5. `dedup_contacts.py` correctly merges FD + FC contacts with phone dedup.
6. `import_contacts.py` successfully imports a test CSV into a Chatwoot dev instance.
7. `import_canned_responses.py` is idempotent: running twice produces the same result.
8. `count_reconciliation.py` correctly compares manifest counts vs Chatwoot API.
9. Every import script logs failures to CSV without aborting.
10. `run_full_export.py` generates a valid `manifest.json`.
11. `run_full_import.py` runs all imports in correct order.
12. `run_all_validators.py` produces a clear pass/fail summary.
13. No credentials are hardcoded. All from env vars.
14. `output/` directories are in `.gitignore`.
