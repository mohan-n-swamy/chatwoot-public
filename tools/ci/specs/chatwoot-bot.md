# Spec: Chatwoot Bot -- WhatsApp Customer Service Bot

## Goal

Build a Python service (`NorthstarOps/chatwoot-bot`) that receives Chatwoot agent-bot webhooks, processes customer messages through a domain logic pipeline, and replies via the Chatwoot Application API. This replaces the existing `freshchat-bot` (TypeScript/Express) by extracting business rules and reimplementing against Chatwoot semantics.

## Context

- Existing bot: `freshchat-bot` at `/Users/developer/code workshop/claude projects/Self-Hosted Organization/selfhost/freshchat-bot/` (TypeScript, Express, FreshChat webhooks). READ this for domain logic patterns. Do NOT copy Freshchat-specific code.
- Stack: Python 3.12+, FastAPI, httpx (async HTTP), Redis, Pydantic, anthropic SDK
- LLM: Claude Haiku 4.5 (primary), OpenAI/Google (fallback chain)
- Deploy: Docker container on selfhost VPS (dev), AWS ECS Fargate (prod)
- This is a SEPARATE repo (`NorthstarOps/chatwoot-bot`), not part of the chatwoot overlay repo.

## Chatwoot Agent-Bot Webhook Contract

### Events the Bot Receives

Chatwoot fires webhook POSTs to the bot's `outgoing_url` via `AgentBots::WebhookJob`.

| Event | Bot action |
|-------|-----------|
| `conversation_created` | Greet customer, offer welcome menu |
| `message_created` (message_type: incoming) | Primary handler: parse intent, run pipeline, reply |
| `conversation_opened` | Resume context if stale, greet |
| `conversation_resolved` | Log, no customer action |
| `conversation_status_changed` | React to pending->open (handoff complete) |
| `conversation_updated` | Acknowledge, no action in v1 |
| `message_updated` | Acknowledge, no action in v1 |

The two events the bot actively processes: `conversation_created` and `message_created` (incoming only).

### Webhook Payload -- `message_created`

```json
{
  "event": "message_created",
  "id": 12345,
  "content": "Where is my report?",
  "content_type": "text",
  "message_type": "incoming",
  "private": false,
  "source_id": "wamid.HBgMOTE5...",
  "created_at": "2026-04-15T10:30:00.000Z",
  "sender": {
    "id": 98765,
    "name": "Priya Sharma",
    "phone_number": "+919876543210",
    "custom_attributes": {}
  },
  "account": { "id": 1, "name": "Self-Hosted Organization" },
  "inbox": { "id": 3, "name": "WhatsApp" },
  "conversation": {
    "id": 7890,
    "status": "pending",
    "channel": "Channel::Whatsapp",
    "custom_attributes": {},
    "meta": {
      "sender": {
        "id": 98765,
        "name": "Priya Sharma",
        "phone_number": "+919876543210",
        "custom_attributes": { "city": "Bangalore" },
        "type": "contact"
      },
      "assignee": null,
      "team": null
    },
    "messages": [
      { "id": 12345, "content": "Where is my report?", "message_type": 0, "created_at": 1713176200 }
    ],
    "labels": [],
    "contact_inbox": { "id": 456, "source_id": "919876543210" }
  }
}
```

Key fields the bot extracts:

| Path | Use |
|------|-----|
| `event` | Route to handler |
| `content` | Customer message text |
| `message_type` | Must be `"incoming"` (0). Ignore outgoing (1), activity (2), template (3). |
| `conversation.id` | Conversation ID for all API calls |
| `conversation.status` | `"pending"` = bot-assigned. `"open"` = human took over. |
| `conversation.meta.sender.phone_number` | Customer phone (E.164: `+91XXXXXXXXXX`) |
| `conversation.meta.sender.name` | Customer display name |
| `conversation.meta.assignee` | If non-null and not the bot: NEVER_INTERRUPT_HUMAN |
| `sender.id` | Chatwoot contact ID for contact update API calls |

### Webhook Payload -- `conversation_created`

Same structure as `message_created` but: `event` is `"conversation_created"`, the conversation object IS the top-level payload (not nested), `messages` array is empty, and there is no `content` field. Bot initiates with greeting -- no customer message exists yet.

### HMAC Signature Verification

Every incoming webhook must be verified. Reject unverified requests with HTTP 401.

Headers Chatwoot sends:

| Header | Value |
|--------|-------|
| `X-Chatwoot-Signature` | `sha256=<hex_digest>` |
| `X-Chatwoot-Timestamp` | Unix timestamp (seconds) as string |
| `X-Chatwoot-Delivery` | UUID (for idempotency) |

Verification algorithm:

```python
import hashlib
import hmac
import time

def verify_signature(body: bytes, timestamp: str, signature: str, secret: str) -> bool:
    """Verify Chatwoot HMAC-SHA256 webhook signature.

    Args:
        body: Raw request body bytes.
        timestamp: Value of X-Chatwoot-Timestamp header.
        signature: Value of X-Chatwoot-Signature header (e.g. "sha256=abc123...").
        secret: The AgentBot's secret token (has_secure_token).

    Returns:
        True if signature is valid.
    """
    expected = hmac.new(
        secret.encode("utf-8"),
        f"{timestamp}.{body.decode('utf-8')}".encode("utf-8"),
        hashlib.sha256
    ).hexdigest()
    return hmac.compare_digest(f"sha256={expected}", signature)
```

Additional checks:
- Reject if `X-Chatwoot-Timestamp` is older than 300 seconds (replay protection).
- Reject if `X-Chatwoot-Signature` is missing or empty.
- Return HTTP 401 on failure. Chatwoot retries 3 times with backoff.

## Repo Structure

```
NorthstarOps/chatwoot-bot/
├── src/
│   ├── webhook/
│   │   ├── app.py                 # FastAPI app, health check, lifespan
│   │   ├── handler.py             # Route webhooks by event type
│   │   └── hmac_verify.py         # HMAC-SHA256 + timestamp verification
│   │
│   ├── chatwoot_client/
│   │   ├── client.py              # Typed async HTTP client (httpx)
│   │   ├── models.py              # Pydantic models for API request/response
│   │   └── retry.py               # Exponential backoff retry logic
│   │
│   ├── domain/
│   │   ├── pipeline.py            # Pipeline orchestrator
│   │   ├── normalizer.py          # Phone + Order ID normalization
│   │   ├── noise_filter.py        # CSAT / bot-echo / stray-ACK detection
│   │   │
│   │   ├── intents/
│   │   │   ├── taxonomy.py        # Intent enum (20 intents)
│   │   │   └── recognizer.py      # LLM-based intent recognition
│   │   │
│   │   ├── enrichment/
│   │   │   ├── crm_client.py      # Self-Hosted Organization CRM API client
│   │   │   ├── oms_client.py      # OMS API client
│   │   │   ├── catalog_client.py  # Test catalog cache
│   │   │   ├── enricher.py        # Orchestrates CRM/OMS, selects active order
│   │   │   └── knowledge_base.py  # SOP/pincode/test-reference data loader
│   │   │
│   │   ├── guards/
│   │   │   ├── auth_gate.py       # Phone-match access control
│   │   │   ├── partner_order.py   # Partner-settled order detection
│   │   │   ├── report_suppress.py # Report delivery gating
│   │   │   └── evaluator.py       # Runs all guards, returns GuardResult
│   │   │
│   │   ├── llm/
│   │   │   ├── handler.py         # Build prompt, call LLM, parse JSON
│   │   │   ├── prompt_builder.py  # System prompt construction
│   │   │   ├── validators.py      # No-hallucination, no-empty-promises, no-canned-loop
│   │   │   └── providers.py       # Claude/OpenAI/Google provider abstraction
│   │   │
│   │   ├── escalation/
│   │   │   ├── service.py         # Dedup, operating hours, self-service clear, assign
│   │   │   └── routing.py         # Inside Sales vs Central Support team routing
│   │   │
│   │   ├── greeting/
│   │   │   └── welcome.py         # Welcome menu for conversation_created
│   │   │
│   │   ├── actions/
│   │   │   ├── executor.py        # Execute action plan (send, escalate, resolve, note)
│   │   │   └── app_nudge.py       # APP_NUDGE injection logic
│   │   │
│   │   └── media/
│   │       ├── downloader.py      # Download media from Chatwoot attachment URLs
│   │       └── stt_client.py      # Groq Whisper speech-to-text
│   │
│   ├── config/
│   │   ├── settings.py            # Pydantic Settings (all env vars)
│   │   ├── constants.py           # Operating hours, thresholds, intent list
│   │   └── redis.py               # Redis connection pool
│   │
│   ├── models/
│   │   ├── pipeline_context.py    # PipelineContext dataclass
│   │   ├── guard_result.py        # GuardResult dataclass
│   │   └── webhook_payload.py     # Pydantic models for Chatwoot webhook payloads
│   │
│   └── utils/
│       ├── phone.py               # Phone normalization (+91 strip, validation)
│       ├── order_id.py            # Order ID normalization (city prefix + digits)
│       ├── logger.py              # Structured JSON logging
│       └── crm_date.py            # CRM date format parser
│
├── data/
│   ├── occ_locations.json         # 76 ServiceHub locations (from freshchat-bot)
│   ├── partner_contacts.json      # 35 partner redirect contacts
│   ├── service_zones.json         # GeoJSON serviceability polygons
│   └── reference/                 # SOPs, pincodes, test database CSVs
│
├── tests/
│   ├── unit/
│   │   ├── test_hmac_verify.py
│   │   ├── test_normalizer.py
│   │   ├── test_noise_filter.py
│   │   ├── test_guards.py
│   │   ├── test_llm_validators.py
│   │   ├── test_escalation.py
│   │   ├── test_action_executor.py
│   │   ├── test_chatwoot_client.py
│   │   └── test_pipeline.py
│   │
│   ├── integration/
│   │   ├── test_webhook_handler.py    # Full webhook -> pipeline -> API mock
│   │   ├── test_crm_enrichment.py     # CRM API integration (staging)
│   │   └── test_llm_roundtrip.py      # Real LLM call
│   │
│   └── conftest.py                    # Shared fixtures, factory functions
│
├── deploy/
│   ├── Dockerfile
│   └── docker-compose.yml             # For selfhost dev
│
├── .github/
│   └── workflows/
│       └── ci.yml                     # pytest + mypy + ruff
│
├── BOT.md                             # Per-module ADRs
├── .env.example
├── pyproject.toml
├── requirements.txt
└── requirements-dev.txt
```

## File Specifications

### `src/webhook/app.py`

FastAPI app. Two endpoints: `GET /health` (returns `{"status": "ok"}`), `POST /webhook` (reads raw body, verifies HMAC via `hmac_verify.py`, parses JSON, routes to `handler.py`, returns 200 immediately). Pipeline processing runs as a background task -- webhook MUST respond within 5 seconds. Chatwoot retries on timeout.

### `src/webhook/handler.py`

Routes by `event` field: `conversation_created` -> greeting handler, `message_created` with `message_type: "incoming"/0` -> pipeline, all others -> acknowledge and drop. Two critical guards before processing: (1) if `conversation.meta.assignee` is non-null and not the bot, drop silently (NEVER_INTERRUPT_HUMAN), (2) if `conversation.status` is `"open"`, human has taken over, drop.

### `src/webhook/hmac_verify.py`

FastAPI dependency (`verify_webhook`). Reads raw body, extracts `X-Chatwoot-Signature` and `X-Chatwoot-Timestamp` headers. Rejects with HTTP 401 if: signature missing, timestamp > 300s old (replay protection), or HMAC mismatch. Uses algorithm from HMAC section above. Returns raw body bytes on success.

### `src/chatwoot_client/client.py`

Typed async HTTP client for Chatwoot Application API. Uses `httpx.AsyncClient`.

```python
class ChatwootClient:
    def __init__(self, base_url: str, token: str, account_id: int):
        self.base_url = f"{base_url}/api/v1/accounts/{account_id}"
        self.token = token
        self._client = httpx.AsyncClient(...)

    async def send_message(self, conversation_id: int, content: str, private: bool = False) -> dict:
        """POST /conversations/{id}/messages"""

    async def assign_conversation(self, conversation_id: int, assignee_id: int = None, team_id: int = None) -> dict:
        """POST /conversations/{id}/assignments"""

    async def update_conversation(self, conversation_id: int, **kwargs) -> dict:
        """PATCH /conversations/{id} -- status, priority, custom_attributes"""

    async def update_contact(self, contact_id: int, **kwargs) -> dict:
        """PATCH /contacts/{id} -- custom_attributes"""

    async def get_messages(self, conversation_id: int, before: int = None) -> list[dict]:
        """GET /conversations/{id}/messages"""

    async def resolve_conversation(self, conversation_id: int) -> dict:
        """PATCH /conversations/{id} with status=resolved"""
```

All methods include the `api_access_token` header. Retry logic in `retry.py`: exponential backoff on 429 and 5xx, max 3 retries.

API error handling:

| Status | Action |
|--------|--------|
| 200 | Success |
| 401 | Log critical (config error), stop |
| 404 | Log warning, skip (stale webhook) |
| 422 | Log with payload, skip |
| 429 | Retry with backoff |
| 5xx | Retry with backoff |

### `src/domain/pipeline.py`

Pipeline orchestrator. Chains all domain layers in order.

```python
async def run_pipeline(payload: dict, client: ChatwootClient) -> None:
    """Full message processing pipeline.

    Layers:
    1. Parse -- extract fields from webhook payload into PipelineContext
    2. Normalize -- phone + order ID normalization
    3. Noise filter -- detect CSAT patterns, bot echoes, stray ACKs
    4. Enrich -- CRM/OMS lookup, active order selection
    5. Guards -- AUTH_GATE, PARTNER_ORDER, REPORT_SUPPRESSION, READ_ONLY, NEVER_INTERRUPT_HUMAN
    6. LLM -- intent recognition, response generation, validation
    7. Execute -- send message, escalate, resolve, private note
    """
```

Emergency fallback: if any layer throws an unhandled exception, catch at pipeline level, send a generic "Sorry, something went wrong. Let me connect you to an agent." message, and escalate to Central Support team.

### `src/domain/normalizer.py`

Phone and order ID normalization.

Phone: strip `+91` prefix for CRM lookups (CRM uses 10-digit format). Store E.164 format on context for Chatwoot API calls.

Order ID patterns (from freshchat-bot): city prefix (3 letters) + digits. Examples: `BLR1234567`, `DEL9876543`, `MUM4567890`. Regex: `[A-Z]{2,4}\d{5,10}`. Extract from message content.

### `src/domain/noise_filter.py`

Detects messages that should be auto-resolved without LLM processing.

Patterns (from freshchat-bot `noise-filter.ts`):
- CSAT patterns: exact match on rating emojis, "Great", "Okay", "Not helpful" (post-survey responses)
- Bot echo: message sender is the bot itself
- Stray ACK: single-word "ok", "thanks", "bye", "thank you" after conversation was resolved within 60 minutes

Action: if noise detected, resolve the conversation (`PATCH status: resolved`) and return. Do not run LLM.

### `src/domain/intents/taxonomy.py`

Enum of all 20 intents. Carried forward from freshchat-bot as-is.

```python
from enum import StrEnum

class Intent(StrEnum):
    REPORT_QUERY = "report_query"
    SPECIALIST_TRACKING = "specialist_tracking"
    RESCHEDULE = "reschedule"
    ORDER_STATUS = "order_status"
    PAYMENT_QUERY = "payment_query"
    FASTING_QUERY = "fasting_query"
    INVOICE_QUERY = "invoice_query"
    VIP_MEMBERSHIP = "vip_membership"
    TEST_PRICING = "test_pricing"
    NEW_BOOKING = "new_booking"
    PACKAGE_SUGGESTION = "package_suggestion"
    SERVICEABILITY = "serviceability"
    CATCH_ALL = "catch_all"
    REFUND_QUERY = "refund_query"
    SAMPLE_ISSUE = "sample_issue"
    COMPLAINT = "complaint"
    REPORT_DISBELIEF = "report_disbelief"
    NEAREST_OCC = "nearest_occ"
    CANCEL = "cancel"
    NON_CUSTOMER = "non_customer"
```

### `src/domain/intents/recognizer.py`

LLM-based intent recognition. Calls Claude Haiku with the customer message + conversation history + enrichment context. Returns structured JSON with intent, entities, and confidence.

Port the system prompt structure from freshchat-bot's `src/prompts/system-prompt.ts`. Change platform-specific references (FreshChat -> Chatwoot). Keep the intent taxonomy, guard instructions, and output format identical.

### `src/domain/enrichment/enricher.py`

Orchestrates CRM and OMS API calls.

1. Look up customer by phone in CRM (`crm_client.py`).
2. Get order list. Select active order (most recent non-cancelled, non-completed).
3. Get order detail for active order (`oms_client.py`).
4. Load knowledge base data if needed (SOPs, pincodes).
5. Store enrichment result on `PipelineContext`.

CRM/OMS APIs are Self-Hosted Organization internal APIs -- unchanged from freshchat-bot. Same endpoints, same auth, same response shapes. The `crm_client.py` and `oms_client.py` are new Python implementations of the same logic in `freshchat-bot/src/integrations/crm-client.ts` and `oms-client.ts`.

### `src/domain/guards/evaluator.py`

Runs all guards and returns a `GuardResult`.

Guards (from freshchat-bot `guards.ts`):

| Guard | Rule | Chatwoot-specific input |
|-------|------|------------------------|
| AUTH_GATE | Owner phone = order phone -> full access; mismatch -> tracking/payment only | Phone from `conversation.meta.sender.phone_number` (strip `+91`) |
| PARTNER_ORDER | Partner name exists + not paid by patient -> block report/invoice | Same CRM data |
| REPORT_SUPPRESSION | Unpaid -> suppress; partner-blocked -> suppress | Same CRM data |
| READ_ONLY | Bot never POSTs cancellations/reschedules/refunds | Architectural constraint |
| NEVER_INTERRUPT_HUMAN | `conversation.meta.assignee` is non-null and not the bot -> drop | Replaces FreshChat `assigned_agent_id` check |
| canEscalate | Within 06:05-22:55 IST | Unchanged |

AUTH_GATE details (from freshchat-bot):
- Sensitive resources: `report`, `invoice`, `test_details` -- require phone match
- Public resources: `tracking_link`, `report_eta`, `payment_status`, `payment_link` -- always allowed
- No active order: block sensitive, allow public (defensive default)

### `src/domain/escalation/service.py`

Handles escalating conversations to human agents.

Logic (from freshchat-bot `escalation.ts`):

1. **Dedup:** Redis SET NX with key `escalated:{conversation_id}`, TTL 30 seconds. If key exists, skip (duplicate webhook).
2. **Operating hours check:** 06:05-22:55 IST. Outside hours: send "Our team is available 6 AM to 11 PM IST" message and resolve.
3. **Self-service clearing:** If order has reschedule link or cancel link, offer those first. Only escalate if customer explicitly requests human.
4. **Private note:** Build a summary note for the agent with OMS link, CRMPortal link, intent, order status.
5. **Assignment:** Assign to team (Inside Sales or Central Support based on routing logic).
6. **Status change:** PATCH conversation status to `"open"`.

### `src/domain/escalation/routing.py`

Determines which team handles the escalation.

From freshchat-bot: Inside Sales handles `new_booking`, `test_pricing`, `package_suggestion`, `serviceability`, `vip_membership`. Central Support handles everything else.

```python
INSIDE_SALES_INTENTS = {
    Intent.NEW_BOOKING, Intent.TEST_PRICING, Intent.PACKAGE_SUGGESTION,
    Intent.SERVICEABILITY, Intent.VIP_MEMBERSHIP
}

def route_escalation(intent: Intent) -> str:
    """Returns 'inside_sales' or 'central_support'."""
    if intent in INSIDE_SALES_INTENTS:
        return "inside_sales"
    return "central_support"
```

Team IDs come from env vars: `INSIDE_SALES_TEAM_ID`, `CENTRAL_SUPPORT_TEAM_ID`.

### `src/domain/greeting/welcome.py`

Greeting message for `conversation_created` events.

Sends a welcome menu message via the Chatwoot API. The message content is a text-based menu (WhatsApp does not support interactive list messages via API in all configurations).

### `src/domain/actions/executor.py`

Executes the action plan produced by the LLM handler.

Action types:
- `send_message`: POST message to conversation (outgoing, non-private)
- `send_private_note`: POST message with `private: true` (agent-only)
- `escalate`: Call escalation service
- `resolve`: PATCH conversation status to `resolved`
- `update_contact`: PATCH contact custom attributes

APP_NUDGE injection (`app_nudge.py`): appends an "Download the Self-Hosted Organization app" CTA to certain responses. Same logic as freshchat-bot.

### `src/config/constants.py`

All constants carried forward from freshchat-bot:

```python
OPERATING_HOURS_START = "06:05"
OPERATING_HOURS_END = "22:55"
MAX_BOT_MESSAGES_BEFORE_ESCALATION = 6
MAX_CLARIFYING_QUESTIONS = 2
MAX_DETAIL_FETCH = 10
REOPEN_WINDOW_MINUTES = 60
MAX_AGENT_ACTIVE_CHATS = 3
ESCALATED_TTL_SECONDS = 30
MESSAGE_DEDUP_TTL = 3600
CONV_LOCK_TTL = 20
```

### `src/config/settings.py`

Pydantic `BaseSettings` class. Required: `chatwoot_api_url`, `chatwoot_bot_token`, `chatwoot_account_id: int`, `hmac_secret`, `crm_api_key`, `anthropic_api_key`. With defaults: `redis_url` (redis://localhost:6379/1), `crm_api_base`, `oms_api_base`, `catalog_api_base`, `llm_model` (claude-haiku-4-5-20251001), `openai_api_key` (""), `google_api_key` (""), `groq_api_key` (""), `sentry_dsn` (""), `shadow_mode` (false), `log_level` (INFO), `inside_sales_team_id` (2), `central_support_team_id` (1). Loads from `.env` file.

### `src/models/webhook_payload.py`

Pydantic models for webhook payloads. Models: `WebhookSender` (id, name, phone_number, custom_attributes), `ConversationMeta` (sender, assignee, team), `WebhookConversation` (id, status, channel, custom_attributes, meta, messages, labels), `MessageCreatedPayload` (event, id, content, message_type, private, sender, conversation, account, inbox), `ConversationCreatedPayload` (event, id, status, channel, meta, messages, contact_inbox). All fields with sensible defaults. Match the webhook payload shapes documented above.

### `src/models/pipeline_context.py`

Mutable dataclass passed through all pipeline layers. Required fields (set at init): `conversation_id`, `phone` (E.164), `phone_10` (10-digit for CRM), `sender_name`, `contact_id`, `message_content`, `message_id`, `conversation_status`, `assignee`. Optional fields set by layers: `order_id`, `order_owner_phone` (normalizer), `active_order`, `orders`, `crm_contact` (enrichment), `guards: GuardResult` (guards), `intent`, `llm_response`, `actions` (LLM), `message_count`, `clarifying_question_count` (tracking).

## Chatwoot API Calls

All under `{CHATWOOT_API_URL}/api/v1/accounts/{ACCOUNT_ID}/`. Auth via `api_access_token` header.

| Operation | Method | Endpoint | Body key fields |
|-----------|--------|----------|----------------|
| Send reply | POST | `/conversations/{id}/messages` | `content`, `message_type: "outgoing"`, `private: false` |
| Private note | POST | `/conversations/{id}/messages` | `content`, `message_type: "outgoing"`, `private: true` |
| Assign agent | POST | `/conversations/{id}/assignments` | `assignee_id` |
| Assign team | POST | `/conversations/{id}/assignments` | `team_id` |
| Update status | PATCH | `/conversations/{id}` | `status: "open"/"resolved"/"pending"` |
| Update custom attrs | PATCH | `/conversations/{id}` | `custom_attributes: {...}` |
| Update contact | PATCH | `/contacts/{id}` | `custom_attributes: {...}` |
| Get messages | GET | `/conversations/{id}/messages?before={msg_id}` | -- |

## Deploy Files

### `deploy/Dockerfile`

```dockerfile
FROM python:3.12-slim

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY src/ src/
COPY data/ data/

EXPOSE 8000

CMD ["uvicorn", "src.webhook.app:app", "--host", "0.0.0.0", "--port", "8000", "--workers", "1"]
```

Single worker (bot is I/O bound, not CPU bound). Async handles concurrency.

### `deploy/docker-compose.yml`

Bot + its own Redis (for dedup/locks). Joins `chatwoot-net` (external) to reach `chatwoot-web:3000`. Port mapping: `8001:8000`. Health check: `curl -sf http://localhost:8000/health`. Depends on `redis:7-alpine` container named `chatwoot-bot-redis`.

### `.github/workflows/ci.yml`

Triggers on push/PR to `main`. Steps: checkout, setup Python 3.12, install deps, `ruff check src/ tests/`, `mypy src/ --ignore-missing-imports`, `pytest tests/unit/ -v --tb=short`.

### `.env.example`

Template with all vars from `src/config/settings.py`. Groups: Chatwoot (API_URL, BOT_TOKEN, ACCOUNT_ID, HMAC_SECRET), Redis (REDIS_URL), Self-Hosted Organization APIs (CRM_API_KEY, CRM_API_BASE, OMS_API_BASE, CATALOG_API_BASE), LLM (ANTHROPIC_API_KEY, LLM_MODEL, OPENAI_API_KEY, GOOGLE_API_KEY), Groq (GROQ_API_KEY), Sentry (SENTRY_DSN), Feature flags (SHADOW_MODE, LOG_LEVEL), Team IDs (INSIDE_SALES_TEAM_ID, CENTRAL_SUPPORT_TEAM_ID).

### `requirements.txt`

`fastapi>=0.115.0`, `uvicorn[standard]>=0.30.0`, `httpx>=0.27.0`, `redis>=5.0.0`, `pydantic>=2.7.0`, `pydantic-settings>=2.3.0`, `anthropic>=0.30.0`, `sentry-sdk[fastapi]>=2.5.0`, `python-dotenv>=1.0.0`

### `requirements-dev.txt`

`pytest>=8.0.0`, `pytest-asyncio>=0.23.0`, `pytest-cov>=4.1.0`, `httpx[test]`, `respx>=0.21.0` (mocking httpx), `ruff>=0.4.0`, `mypy>=1.10.0`

## Tests

### `tests/unit/test_hmac_verify.py`

- Valid signature -> passes.
- Wrong signature -> fails.
- Missing signature header -> fails.
- Timestamp older than 300s -> fails (replay protection).
- Empty body -> correct behavior (valid HMAC of empty string).
- Timing-safe comparison (not vulnerable to timing attacks -- verified by using `hmac.compare_digest`).

### `tests/unit/test_normalizer.py`

Phone normalization:
- `+919876543210` -> `9876543210` (10-digit for CRM), `+919876543210` (E.164)
- Various formats (see data-migration spec normalize_phones tests)

Order ID extraction from message content:
- `"Where is my report for BLR1234567?"` -> `"BLR1234567"`
- `"Order DEL987"` -> `"DEL987"`
- `"No order ID here"` -> `None`
- Multiple order IDs in message -> first one extracted.

### `tests/unit/test_noise_filter.py`

- CSAT responses detected: rating emojis, "Great", "Okay", "Not helpful"
- Bot's own messages ignored (message_type = outgoing)
- Stray ACK after recent resolve: "ok", "thanks", "bye"
- Normal customer message NOT filtered.

### `tests/unit/test_guards.py`

AUTH_GATE:
- Phone matches order owner -> all resources allowed.
- Phone mismatch -> sensitive blocked, public allowed.
- No active order -> defensive: sensitive blocked.

PARTNER_ORDER:
- Partner name set + not paid by patient -> block report/invoice.
- D2C order -> allow everything.

REPORT_SUPPRESSION:
- Unpaid order -> suppress report.
- Paid order -> allow report.

NEVER_INTERRUPT_HUMAN:
- Assignee is null -> allow bot.
- Assignee is the bot -> allow bot.
- Assignee is a human agent -> block bot.

### `tests/unit/test_escalation.py`

- Dedup: second escalation within 30s -> skipped.
- Outside operating hours -> message sent, conversation resolved, no assignment.
- Within operating hours -> assignment to correct team.
- Self-service links offered before escalation.
- Private note built with OMS + CRMPortal links.

### `tests/unit/test_action_executor.py`

- `send_message` action -> calls `client.send_message`.
- `escalate` action -> calls escalation service.
- `resolve` action -> calls `client.resolve_conversation`.
- APP_NUDGE injected when applicable.
- Unknown action type -> logged as warning, skipped.

### `tests/unit/test_chatwoot_client.py`

- Successful API call -> returns parsed response.
- 429 -> retries with backoff.
- 5xx -> retries with backoff.
- 401 -> raises immediately (no retry).
- 404 -> returns None or raises specific exception.
- Max retries exceeded -> raises.

### `tests/unit/test_pipeline.py`

Full pipeline with mocked dependencies:
- Happy path: message -> normalize -> enrich -> guards pass -> LLM -> send reply.
- Noise filtered: CSAT message -> auto-resolve, no LLM call.
- Guard blocked: NEVER_INTERRUPT_HUMAN -> drop silently.
- Escalation: 6 bot messages -> auto-escalate.
- Exception in any layer -> emergency fallback message + escalation.

### `tests/integration/test_webhook_handler.py`

Uses FastAPI TestClient.
- POST valid webhook payload with correct HMAC -> 200, pipeline processes.
- POST with invalid HMAC -> 401.
- POST with stale timestamp -> 401.
- POST non-message event -> 200, no processing.

### `BOT.md`

Per-module ADR file. For each module, document:
- What it does
- Which freshchat-bot file it replaces
- Key business rules extracted
- What changed for Chatwoot (and why)
- What was NOT migrated (and why)

## Definition of Done

1. All files in the repo structure above exist.
2. `pytest tests/unit/` passes with all tests green.
3. `ruff check src/ tests/` passes (no lint errors).
4. `mypy src/ --ignore-missing-imports` passes (no type errors).
5. `docker build -f deploy/Dockerfile .` succeeds.
6. `/health` endpoint returns 200.
7. `/webhook` endpoint verifies HMAC correctly (rejects bad signatures with 401).
8. Pipeline processes a `message_created` webhook end-to-end with mocked CRM/LLM.
9. Pipeline processes a `conversation_created` webhook and sends greeting.
10. Escalation service assigns to correct team based on intent.
11. Noise filter auto-resolves CSAT responses.
12. All 20 intents are defined in the taxonomy enum.
13. Guard evaluator correctly implements AUTH_GATE, PARTNER_ORDER, REPORT_SUPPRESSION, NEVER_INTERRUPT_HUMAN.
14. `.env.example` documents all required environment variables.
15. `BOT.md` has ADR entries for at least: webhook handler, HMAC verification, pipeline, guards, escalation.
16. CI workflow (`ci.yml`) runs pytest + mypy + ruff.
17. No credentials hardcoded anywhere.
