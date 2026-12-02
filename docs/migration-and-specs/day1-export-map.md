---
date: 2026-04-12
type: research
status: active
tags: [research, export-map, chatwoot, freshdesk, freshchat, migration, api]
source: "[[chatwoot-migration-from-freshworks]]"
notebook_id: 8d1fb9e5-8ebe-45a7-a2af-f6c46ed8c37a
parent: "[[chatwoot-migration-from-freshworks]]"
---

# Day-1 Config Export Map — Freshdesk + Freshchat → Chatwoot

Every exportable object from the Freshworks side, with API endpoint, format, Chatwoot target, and import approach. Use with [[chatwoot-migration-playbook]] Weeks 1–3.

**Rule of thumb:** Data (tickets, contacts, messages) can be scripted. Logic (automations, SLAs, IntelliAssign, bot flows) must be rebuilt by hand.

## Freshdesk → Chatwoot

### Bulk shortcut

**`POST /api/v2/account/export`** — asynchronously generates an XML dump containing tickets, full conversation history, solution articles, customer lists. Response is a download URL when ready. This is the single most reliable "capture everything" call. Use in parallel with granular endpoints to cross-check counts.

### Granular endpoints

| Freshdesk object | API endpoint | Format | Chatwoot target | Import approach |
|---|---|---|---|---|
| Tickets | `GET /api/v2/tickets?per_page=100&page=N` (paginated) | JSON | `conversations` + `messages` | Custom script: for each ticket, create a conversation with the source contact, then append each reply/conversation thread as messages. Preserve created_at, agent_id mappings, status, priority via custom attributes. |
| Ticket conversations (replies) | `GET /api/v2/tickets/:id/conversations` | JSON | `messages` under the conversation | Include in the same script as tickets. Map `user_id` to the Chatwoot agent via email lookup. |
| Contacts | `GET /api/v2/contacts?per_page=100&page=N` | JSON | `contacts` | **Best path:** Chatwoot CSV import via UI (`POST /api/v1/accounts/:id/contacts/import`) after flattening + phone normalisation. Consolidate with Freshchat users by phone number. |
| Companies | `GET /api/v2/companies` | JSON | Custom attribute on contacts (Self-Hosted Organization is B2C, no Enterprise companies model needed) | Scripted. Add company name as `contact.additional_attributes.company`. Skip companies model entirely. |
| Agents | `GET /api/v2/agents` | JSON | `users` (via invite) | Manual: invite each agent via Chatwoot UI, then run a script to assign role + team membership. |
| Groups | `GET /api/v2/groups` | JSON | `teams` | Manual — small number of groups. |
| Ticket fields | `GET /api/v2/ticket_fields` | JSON | `custom_attribute_definitions` (conversation-scope) | Scripted. Map field types (text, dropdown, date) to Chatwoot attribute types. Field ordering and section grouping has no direct equivalent. |
| Canned responses | `GET /api/v2/canned_responses` | JSON | `canned_responses` | Scripted via `POST /api/v1/accounts/:id/canned_responses`. Plaintext body transfers cleanly; HTML needs sanitisation. |
| Scenario automations (macros) | `GET /api/v2/scenario_automations` | JSON | `macros` | Scripted with action mapping: Freshdesk `actions` array → Chatwoot macro `actions` array. Not all action types have direct equivalents (e.g. "add time to due date" maps to Community overlay SLA model, manual review required). |
| Dispatchr rules (create-time) | `GET /api/v2/automations/1/rules` | JSON | `automation_rules` with `conversation_created` event | Manual rebuild. Condition and action mapping is 1:1 for most common patterns. |
| Observer rules (update-time) | `GET /api/v2/automations/3/rules` | JSON | `automation_rules` with `conversation_updated` or `message_created` | Manual rebuild. Be careful with triggers on custom-field changes — confirm Chatwoot supports the same trigger. |
| Supervisor rules (time-based) | `GET /api/v2/automations/2/rules` | JSON | **Community overlay** `ScheduledRule` model + Sidekiq cron service | List them. Build the time-based-automation overlay component (Week 3 of [[chatwoot-migration-playbook]]). Each Supervisor rule maps to a `ScheduledRule` with conditions + actions evaluated on a schedule. |
| SLA policies | `GET /api/v2/sla_policies` | JSON | `sla_policies` (**Community overlay**, clean-room MIT build) | Manual rebuild via overlay-built Settings → SLA Policies UI. Map business hours, target FRT and resolution timers, priority-based exceptions. |
| Business hours | `GET /api/v2/business_hours` | JSON | Community overlay `OverlayBusinessHours` model (extends core Chatwoot business hours with timezone-aware schedule + holidays via `business_time` gem) | Manual rebuild. Time-zone aware. |
| Solution categories | `GET /api/v2/solutions/categories` | JSON | Help Center portal categories | Scripted. Use `POST /api/v1/portals/:slug/categories`. |
| Solution folders | `GET /api/v2/solutions/categories/:id/folders` | JSON | Portal sections | Scripted. |
| Solution articles | `GET /api/v2/solutions/folders/:id/articles` | JSON + HTML body | Portal articles | Scripted via `POST /api/v1/portals/:slug/categories/:id/articles`. Body is HTML — Chatwoot Help Center accepts markdown; convert via pandoc. |
| CSAT surveys | `GET /api/v2/surveys` | JSON | `csat_survey_responses` history + rebuild survey config | **Manual rebuild.** Historical responses can be appended as custom attributes on conversations for reporting continuity. |
| Email mailboxes | `GET /api/v2/email_configs` | JSON | `channel/email` inboxes | Manual — usually only 1–3 mailboxes. Re-auth IMAP/SMTP. |
| Custom objects (CRM) | `GET /api/v2/objects/*` | JSON | No equivalent | Archive externally. Chatwoot does not have a native custom-object system. |
| Ticket templates | `GET /api/v2/ticket_templates` | JSON | `canned_responses` with sufficient structure | Scripted. |
| Webhook configurations | Freshdesk admin UI (no API) | — | Chatwoot webhook settings | Manual. Re-register each downstream endpoint in Chatwoot with HMAC-signed events. |

## Freshchat → Chatwoot

### Bulk data path

**`POST /reports/raw`** with event type `Chat-Transcript` — batch exports complete conversation history as NDJSON/CSV over an asynchronous download link. This is the richest path for messages and session metadata. Pair with standard v2 endpoints for non-conversation objects.

### Granular endpoints

Freshchat API base: `https://<subdomain>.freshchat.com/v2/`

| Freshchat object | API endpoint | Format | Chatwoot target | Import approach |
|---|---|---|---|---|
| Users (customer contacts) | `GET /v2/users` | JSON | `contacts` | Deduplicate with Freshdesk contacts by phone, merge into Chatwoot CSV import. |
| Agents | `GET /v2/agents` | JSON | `users` | Manual invite + role assignment. |
| Groups (teams) | `GET /v2/groups` | JSON | `teams` | Manual. |
| Channels (topics) | `GET /v2/channels` | JSON | `inboxes` (per channel) | Manual. For WhatsApp, you have one inbox and the topics become labels or custom attributes. |
| Conversations (metadata) | `GET /v2/conversations/:conversation_id` (per-conversation) | JSON | `conversations` | **Known issue:** single-conversation endpoint has pagination limits. Use `POST /reports/raw` with Chat-Transcript for bulk. |
| Messages | Via Chat-Transcript report | JSON/NDJSON | `messages` | Script-load into Chatwoot. Preserve sent_time, sender_alias, attachments. Map Freshchat agent_id → Chatwoot user_id via email. |
| Canned responses | `GET /v2/canned-responses` (if enabled) | JSON | `canned_responses` | Scripted. |
| IntelliAssign config | Freshchat admin UI + `GET /v2/groups/:id` bandwidth settings | JSON | **Community overlay** `CapacityAwareHandler` service + per-`InboxMember` `max_open_conversations` column | **Manual rebuild via overlay-built inbox settings UI.** Map each Freshchat group's load level and conversation-limit settings to a per-agent capacity. Bandwidth algorithms are proprietary; approximate with max-concurrent conversations per agent. |
| Bot stories (Freshchat Bot Builder flows) | Proprietary format, no public API export | — | Chatwoot `agent_bot` framework | **Manual rebuild.** Keep existing `freshchat-bot` Python service if the logic is in code; rewire its webhook to Chatwoot. If logic lives only in Freshchat Bot Builder UI, you're rewriting it. Budget accordingly. |
| Business hours | Admin UI | — | Community overlay `OverlayBusinessHours` config | Manual. |
| Widget configs | Admin UI | — | `channel/web_widget` inbox | Not relevant for Self-Hosted Organization (WhatsApp only). Skip. |
| Message templates (HSM) | Synced from Meta WABA | — | Auto-synced by Chatwoot after WABA re-link | No action — Chatwoot pulls templates from Meta automatically once WABA is connected. |
| Reports / dashboards | Freshchat Reports UI | CSV | Chatwoot built-in reports + ship raw events to Self-Hosted Organization's existing analytics stack | Not importable. Use Chatwoot's standard reports for agent/team/CSAT/volume; ship audit log + SLA event webhooks to Self-Hosted Organization's data warehouse for custom reporting. No need to build custom dashboards inside Chatwoot. |

### Freshchat gotchas

- **Reporting API delay:** raw reports take 5–30 minutes to generate for large accounts. Run the export well before cutover.
- **User merge pain:** Freshchat allows a single end-user to have multiple `user_id`s across conversations. Consolidate by phone number during the import script.
- **WhatsApp opt-in:** if your Freshchat account tracks opt-in status separately (24-hour session windows), that data is not exposed in the export — consider it reset on cutover and let the 24-hour window rebuild naturally.

## Chatwoot import endpoints reference

For reference during script-writing. Base URL: `https://chat.ops.example.orgternal/api/v1/accounts/:account_id/`

| Operation | Endpoint | Notes |
|---|---|---|
| Create contact | `POST /contacts` | Fields: name, email, phone_number, identifier, custom_attributes |
| Bulk contact import | UI: Settings → Contacts → Import, or internal `POST /contacts/import` with CSV | Preferred for >1K contacts |
| Search contact | `GET /contacts/search?q=<phone>` | For dedup during import |
| Create conversation | `POST /conversations` | Body: source_id, inbox_id, contact_id, status, assignee_id, additional_attributes |
| Create message | `POST /conversations/:id/messages` | Body: content, message_type (incoming/outgoing/activity), private (for internal notes), sender type |
| Create canned response | `POST /canned_responses` | Body: short_code, content |
| Create macro | `POST /macros` | Body: name, actions (array of action objects) |
| Create automation rule | `POST /automation_rules` | Body: name, event_name, conditions, actions |
| Create custom attribute definition | `POST /custom_attribute_definitions` | Body: attribute_display_name, attribute_key, attribute_display_type, attribute_model (conversation/contact) |
| Create webhook | `POST /webhooks` | Body: url, subscriptions[] |
| Create SLA policy (Community overlay) | `POST /sla_policies` | Community overlay endpoint, admin-only via Pundit |
| Create team | `POST /teams` | Body: name, allow_auto_assign |
| Create inbox | `POST /inboxes` | Channel-specific: WhatsApp Cloud API, FB, email, etc. |
| Help Center article | `POST /portals/:slug/categories/:id/articles` | Markdown body |

## Import sequence (maintain referential integrity)

1. **Agents** — invite + role assign (manual UI, then API)
2. **Teams** — create teams, assign agents
3. **Inboxes** — WhatsApp inbox created via Embedded Signup in Week 4/7, others manually now
4. **Business hours + SLA policies** — Community overlay config (overlay-built Settings UI)
5. **Custom attribute definitions** — must exist before conversations are imported
6. **Contacts** — bulk CSV import
7. **Conversations** — script-based, attach to contact_id + inbox_id
8. **Messages** — script-based, attach to conversation_id
9. **Canned responses + macros + automation rules** — after core data loaded, so rule-testing uses real data
10. **Help center articles** — any time after portal is created
11. **Webhooks** — last, so downstream consumers don't receive events during bulk imports

## Idempotency + retries

The migration scripts should be **idempotent** — re-runnable without duplicating records. Strategy:

- Store a `source_system_id` in Chatwoot's `additional_attributes` on every imported record (e.g., `freshdesk_ticket_id`, `freshchat_user_id`).
- Before creating a record, `GET` by `source_system_id` and upsert.
- Log every create/update to a migration audit file on S3 with timestamps and record IDs for rollback.

## Estimated engineering time

| Component | Hours |
|---|---|
| Infra + Chatwoot Community deploy + overlay scaffold | 40 |
| Freshdesk export + parse scripts | 30 |
| Freshchat export + parse scripts | 30 |
| Import scripts (contacts, conversations, messages, canned responses, custom attrs) | 50 |
| Manual config rebuild (teams, SLAs, business hours, automation rules, KB) | 40 |
| freshchat-bot v2 (rewire against Chatwoot agent-bot webhook) | 80 |
| Supervisor-equivalent time-based automation sidecar (if needed) | 40 |
| Agent training materials + training sessions | 20 |
| Cutover weekend + monitoring | 20 |
| **Total** | **350 hours** |

Divide across roles per [[chatwoot-migration-playbook]] team structure.

## Related

- [[chatwoot-migration-from-freshworks]] — research hub
- [[chatwoot-migration-decision-memo]] — recommendation
- [[chatwoot-migration-playbook]] — 8-week plan
- [[freshchat-bot]] — existing Python bot to rewire
