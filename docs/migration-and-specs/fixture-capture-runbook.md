# Runbook: R2 T-001 — dev Chatwoot fixture capture

**Purpose**: Stand up a throwaway dev Chatwoot on the VPS, provision an agent bot,
capture REAL signed agent-bot webhook payloads (SC-002 ground truth), reconcile the
prod-bot adapter's payload-mapper + HMAC verify against them, then tear down.

**Status**: EXECUTED 2026-06-22. Fixtures captured, mapper+verify reconciled, T-002 F1 gate green.

---

## What this proved (the point of T-001)

The scaffolded adapter (`freshchat-bot/src/integrations/chatwoot/`, commit `ec0f0a1`) was
**doc-derived and wrong in 4 ways**. Real captured deliveries (live Chatwoot v4.14.2) corrected:

| # | Doc-derived guess | Real contract (verified `lib/webhooks/trigger.rb` + fixtures) |
|---|---|---|
| 1 | HMAC over raw body | HMAC over **`"{timestamp}.{body}"`** |
| 2 | signature = bare hex | signature = **`sha256=` + hex** |
| 3 | key = inbox `hmac_token` | key = **agent-bot `secret`** (`agent_bot.secret`, listener passes `secret: agent_bot.secret`) |
| 4 | single `payload.conversation.{...}` envelope | **two envelopes**: `message_created` nests under `conversation`; `conversation_*` events are **flat** (fields top-level, no envelope) |

Also: agent-bot listener fires `conversation_opened` + `conversation_resolved` (not just the
4 events the spec listed) → added to the mapper's KNOWN_EVENTS. Assignment rides on
`conversation_updated` with `changed_attributes: [{assignee_id:{previous,current}}]` + `meta.assignee.type:"user"`.

Headers on every signed delivery: `X-Chatwoot-Signature`, `X-Chatwoot-Timestamp`, `X-Chatwoot-Delivery`.

---

## Stand-up

```bash
# 1. GHCR auth (classic PAT, read:packages, NO expiry — gho_ OAuth tokens expire and break this)
ssh selfhost 'echo <PAT> | docker login ghcr.io -u mohan-n-swamy --password-stdin'

# 2. Compose lives at VPS /tmp/r2dev/docker-compose.yml (mem-capped: pg 384m·redis 96m·web 1g → ~2GB ceiling)
ssh selfhost 'docker pull ghcr.io/mohan-n-swamy/chatwoot-public:latest'
ssh selfhost 'cd /tmp/r2dev && docker compose -p r2dev up -d'

# 3. Wait for Rails (db:chatwoot_prepare runs migrations on boot, ~1-2 min). Marker:
ssh selfhost 'docker logs r2dev-web-1 2>&1 | grep "Listening on"'   # http://0.0.0.0:3000
ssh selfhost 'curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:3009/'  # 302 = alive
```

Pre-flight gate (T-011): `ssh selfhost 'free -h'` → need ≥2 GB available. Measured 4.7 GB free at capture.

## Provision (no browser)

`rails console` / `rails runner` are faster + deterministic than the web UI. Both share the
same Rails env → identical result; runner = console with a script piped in (non-interactive).
Idempotent steps: find_or_create account/user/inbox/AgentBot/join/contact/conversation.
Key: AgentBot needs both `outgoing_url: http://capture:3010` AND a non-blank `secret`
(that's what signs — NOT the inbox hmac_token).

### Option A — interactive `rails console` (heredoc-piped REPL)

The REPL echoes each expression's return value (richer visibility than runner's `puts`-only).
End with `exit`. Filter the boot/log noise out of stdout:

```bash
ssh selfhost 'docker exec -i r2dev-web-1 bundle exec rails console 2>&1' <<'RUBY' | grep -vE "Loading|Deprecat|RubyLLM|Sidekiq|ActiveJob|warning:|^[IWE], "
acct  = Account.find_or_create_by!(name: 'R2Dev')
u     = User.find_by(email: 'r2dev@example.com') || User.create!(name: 'R2 Admin', email: 'r2dev@example.com', password: 'R2devThrowaway!1', password_confirmation: 'R2devThrowaway!1', confirmed_at: Time.now)
AccountUser.find_or_create_by!(account: acct, user: u) { |au| au.role = :administrator }
chan  = Channel::Api.create!(account: acct)
inbox = Inbox.find_or_create_by!(account: acct, channel: chan) { |i| i.name = 'R2Dev API Inbox' }
bot   = AgentBot.find_or_create_by!(name: 'R2Dev Capture Bot') { |b| b.account = acct; b.outgoing_url = 'http://capture:3010'; b.bot_type = :webhook }
bot.update!(secret: SecureRandom.alphanumeric(24)) if bot.secret.blank?
AgentBotInbox.find_or_create_by!(inbox: inbox, agent_bot: bot) { |abi| abi.status = :active }
contact = Contact.find_or_create_by!(account: acct, identifier: 'r2dev-contact-1') { |c| c.name = 'R2 Test Customer'; c.phone_number = '+919999900001' }
ci      = ContactInbox.find_or_create_by!(contact: contact, inbox: inbox) { |x| x.source_id = 'r2dev-src-1' }
conv    = Conversation.find_or_create_by!(account: acct, inbox: inbox, contact: contact, contact_inbox: ci)
puts "OK acct=#{acct.id} inbox=#{inbox.id} bot=#{bot.id} conv=#{conv.id}"
exit
RUBY
```

Grab the API token cleanly (markers strip the Rails log lines that otherwise pollute stdout):

```bash
RAW=$(ssh selfhost 'docker exec -i r2dev-web-1 bundle exec rails runner "puts %q{===TOK===} + User.find_by(email: %q{r2dev@example.com}).access_token.token + %q{===END===}" 2>/dev/null')
TOKEN=$(echo "$RAW" | grep -oE '===TOK===[A-Za-z0-9]+===END===' | sed 's/===TOK===//; s/===END===//')
```

### Option B — `rails runner` with a script file

```bash
ssh selfhost 'docker exec -i r2dev-web-1 bundle exec rails runner - < /tmp/r2dev-provision.rb'
# script prints account_id, inbox_id, bot_secret, conversation_id, api_access_token
```

## Capture

Capture server (`/tmp/r2dev/capture/server.py`) listens on `capture:3010` (internal docker net),
dumps each POST (headers + body) to `/tmp/r2dev/capture/out/NNN-<event>.json`.

Drive events via the Chatwoot API (real ingress → fires the agent-bot listener properly;
`find_or_create` alone does NOT fire lifecycle webhooks):

```bash
TOKEN=<api_access_token>
# message_created
curl -sX POST http://127.0.0.1:3009/api/v1/accounts/1/conversations/1/messages \
  -H "api_access_token: $TOKEN" -H 'Content-Type: application/json' \
  -d '{"content":"...","message_type":"incoming"}'
# status events: toggle_status {open|resolved}; assignment: /assignments {assignee_id:1}
```

Webhook delivery is async (Sidekiq high queue) — poll `/tmp/r2dev/capture/out/` for files.

## Reconcile (the deliverable)

```bash
scp 'selfhost:/tmp/r2dev/capture/out/*.json' \
  'freshchat-bot/tests/fixtures/chatwoot/'
cd freshchat-bot && npx jest tests/integrations/ && npx tsc --noEmit
```

F1 GATE: `tests/integrations/payload-mapper.test.ts` (fixture-driven) + `webhook-verify.test.ts`
must be green before T-002 closes. 22/22 green 2026-06-22.

## Teardown

```bash
ssh selfhost 'cd /tmp/r2dev && docker compose -p r2dev down -v'   # -v drops the throwaway pg volume
ssh selfhost 'docker ps -a --filter name=r2dev --format "{{.Names}}"'  # expect empty
# image kept (1.87GB) for re-runs; remove with: docker rmi ghcr.io/mohan-n-swamy/chatwoot-public:latest
```

## Security notes

- Dev secrets (`bot_secret`, `api_access_token`, throwaway pg password) are throwaway — die with `down -v`.
- The classic PAT used for `docker login` is stored unencrypted at VPS `/root/.docker/config.json`
  and (if pasted in a session) lands in the transcript → **revoke + remint after use** if exposed.
- Fixtures contain a real customer-shaped contact (`+919999900001`, synthetic) — no real patient PII.
- Signatures in fixtures are one-way HMAC — safe to commit.
