---
date: 2026-04-12
type: research
status: active
tags: [research, chatwoot, freshdesk, freshchat, whatsapp, migration, customer-support, open-source, NorthstarOps]
source: NotebookLM notebook "Research: Chatwoot migration from Freshchat+Freshdesk (WhatsApp, 100K/mo)" + Chatwoot GitHub source + Chatwoot docs repo + official docs + HN threads + comparison articles
notebook_id: 8d1fb9e5-8ebe-45a7-a2af-f6c46ed8c37a
promote_to: ""
companions:
  - "[[chatwoot-migration-decision-memo]]"
  - "[[chatwoot-migration-playbook]]"
  - "[[chatwoot-day1-export-map]]"
  - "[[chatwoot-community-build-plan]]"
---

# Chatwoot Migration from Freshdesk + Freshchat — Research Hub

Deep-research note on migrating [[Self-Hosted Organization]]'s customer-support stack (Freshdesk ticketing + Freshchat WhatsApp frontend) to self-hosted [[Chatwoot]]. Target scale: ~100K WhatsApp conversations per month, ~30 agents, WhatsApp as the only customer channel, internal ticketing for dispatch and escalation. Drivers: cost, customisation, and deteriorating Freshdesk support.

This is the hub. Decision memo lives in [[chatwoot-migration-decision-memo]]. Phased cutover plan lives in [[chatwoot-migration-playbook]]. Config export inventory lives in [[chatwoot-day1-export-map]].

## TL;DR

- **Recommended path: Chatwoot Community (MIT) + a Mohan-built clean-room overlay built with Claude Code (Opus 4.6).** Engineering team is one person plus an LLM pair-programmer. See [[chatwoot-community-build-plan]] and [[chatwoot-migration-1pager]]. The Enterprise License is surprisingly thin — the features Self-Hosted Organization needs (SLA, audit, custom roles, agent capacity, SAML) total only ~1,600 lines of Ruby in `enterprise/app/` and can be cleanly re-implemented in ~270 wall-clock hours of solo build with Claude Code, using mature MIT-licensed gems (`audited`, `rolify`, `omniauth-saml`, `business_time`).
- **Why not Enterprise:** at $99/agent/month list, Enterprise Self-Hosted is ~$107K over 3 years in license fees alone — for code that totals under 2K LOC. Better economics to own the overlay. The Community+build path is also the only option that fully avoids vendor lock-in.
- **Why not Community raw:** missing audit logs alone kills DPDP sign-off. You cannot ship Community without a build plan for the gaps.
- **Why not a 4-person team:** Mohan + Claude Code can do the work alone at ~30 focused hours/week for 8 weeks. Hiring a Rails team adds $72K/3yr in salaries that the solo path avoids entirely. Bus-factor risk is real and is mitigated by a backup engineer on standby + ADR discipline + retained Claude Code transcripts.
- **Cost outcome at 30 agents, 100K/mo (3-year totals):** Freshworks status quo ≈ $175K • Chatwoot Enterprise Self-Hosted ≈ $182K • Chatwoot Community + 4-person team build ≈ $176K • **Chatwoot Community + solo Mohan + Claude Code (RECOMMENDED) ≈ $19K cash / $64K all-in including Mohan opportunity cost**. Cash savings vs Freshworks: ~$156K over 3 years. Year 2+ steady-state cash: ~$6K/year vs Freshworks $58K/year — a 90% reduction in OPEX.
- **WhatsApp number portability works.** You can keep the same number and approved HSM templates by moving the WABA between Meta Business Manager accounts via Embedded Signup / OTP verification. **Existing open 24-hour sessions and conversation history do NOT migrate** — you export contacts as CSV and re-seed Chatwoot.
- **Customisation story is strong.** Full REST API (v1 account + v2 platform), webhook framework with HMAC signing (`WebhookSecretable` concern), `AgentBot` webhook contract, Vue 3 + Vite + Tailwind frontend. No sandboxed plugin system — you either customise by (a) using the public API + webhooks + custom agent bots [safe], or (b) forking and patching [maintenance burden]. The `enterprise/` licence forbids shipping modifications of enterprise code in prod without a subscription.
- **Feature gaps vs Freshdesk exist.** Time-based automation (Supervisor), parent-child ticket hierarchies, and Freshdesk's marketplace app ecosystem have no native equivalent. Most are workable via the Chatwoot Application API and custom services (40–80h engineering each).
- **Production readiness at 100K/mo.** Chatwoot requirements say 8GB RAM handles ~20K conversations/day — 100K/month = ~3.3K/day which fits comfortably on a single box, but for HA + peak capacity plan for multi-node Web + Sidekiq worker split behind Postgres + Redis. Backup must include `.env` (encryption keys), DB, and object storage. `pgvector` is required from v4 onward.
- **Biggest hidden risks (ranked):** (1) **bus factor of 1 — Mohan unavailable mid-build** (mitigated by named backup engineer + ADR discipline + retained Claude Code transcripts); (2) Mohan burnout from solo intensity (mitigated by 50-hr cap + Weeks 9–10 buffer + CX team owns agent training); (3) Pundit policy coverage gap allowing privilege escalation in custom roles overlay (mitigated by mandatory pen-test pre-cutover); (4) SLA engine correctness (timezone + business-hours math); (5) Claude-generated subtle bugs that pass tests (mitigated by Mohan reading every PR end-to-end + adversarial test cases written by Mohan); (6) rewiring the existing `freshchat-bot` against Chatwoot's `AgentBot` webhook contract.
- **Fork ecosystem is healthy-ish** (6,857 forks, top fork `fazer-ai/chatwoot` adds internal chat, scheduled messages, Baileys + Z-API). None add SLA/audit-log replacements. Adopting a fork is NOT recommended; contribute upstream or maintain a thin patch overlay.

## Scope and assumptions

- **Customer channel:** WhatsApp only. No web chat, no email from customers, no social.
- **Internal:** ~30 agents across multiple teams (diagnostics dispatch, clinical escalation, billing). Ticketing today in Freshdesk.
- **Volume:** 100,000 conversations/month. Clarify whether "conversations" = WhatsApp threads opened (~3.3K/day) or broader contact touches. This doc assumes WhatsApp threads.
- **Compliance:** India DPDP + healthcare operational guardrails. Audit trail on agent access to patient PII is required.
- **Existing tooling:** [[freshchat-bot]] (Python, production, WhatsApp business logic) — must be rewired to Chatwoot.
- **Deployment:** Self-hosted on Self-Hosted Organization's AWS, NOT Chatwoot Cloud. Cloud was considered but data sovereignty makes it a non-starter.

## Sources (ingested into NotebookLM)

### Official Chatwoot
- [Chatwoot pricing](https://www.chatwoot.com/pricing)
- [Chatwoot self-hosted pricing](https://www.chatwoot.com/pricing/self-hosted-plans/)
- [Chatwoot GitHub repo](https://github.com/chatwoot/chatwoot) (cloned locally at `claude projects/Self-Hosted Organization/chatwoot`)
- [Chatwoot developer docs](https://developers.chatwoot.com/) (docs repo cloned at `chatwoot-docs`)
- [System requirements](https://developers.chatwoot.com/self-hosted/deployment/requirements)
- [Migration guide: Freshdesk → Chatwoot](https://www.chatwoot.com/hc/user-guide/articles/1696159781-how-to-migrate-from-freshdesk-to-chatwoot)
- [Migrations user guide category](https://www.chatwoot.com/hc/user-guide/en/categories/migrations)
- Bundled source: deployment, config/ops, integrations/channels, dev/API, source tour (README + routes.rb + schema.rb), WhatsApp service implementation, core models, licensing split

### Freshworks
- [Freshdesk pricing](https://www.freshworks.com/freshdesk/pricing/)
- [Freshchat pricing](https://www.freshworks.com/live-chat-software/pricing/)
- [Freshdesk export tickets](https://support.freshdesk.com/support/solutions/articles/225158-how-do-i-export-my-tickets-from-freshdesk-)
- [Freshdesk import/export customer data](https://support.freshdesk.com/support/solutions/articles/196491-importing-and-exporting-customer-data)
- [Freshdesk migrate WhatsApp number](https://support.freshdesk.com/support/solutions/articles/50000011781-migrate-your-existing-whatsapp-number-to-freshworks)
- [Freshchat raw chat data export](https://crmsupport.freshworks.com/support/solutions/articles/50000004681-how-can-i-fetch-the-raw-data-of-my-chats-)
- [Freshchat API conversations thread](https://community.freshworks.dev/t/how-to-get-all-the-conversations-between-the-agent-and-user-in-freshchat-v2-conversations-conversation-id-does-not-get-me-all-the-conversations/1371)
- [Make.com Freshchat module docs](https://www.make.com/en/help/apps/communication/freshchat)

### Community and comparison
- [HN: Chatwoot 4.0 launch (Apr 2025)](https://news.ycombinator.com/item?id=43840012)
- [HN: Chatwoot YC W21 launch](https://news.ycombinator.com/item?id=26501527)
- [HN: Front-to-Chatwoot production experience](https://news.ycombinator.com/item?id=32982485)
- [eesel: Chatwoot 2025 overview](https://www.eesel.ai/blog/chatwoot)
- [eesel: Open-source Freshdesk alternatives](https://www.eesel.ai/blog/freshdesk-alternative-open-source)
- [G2: Chatwoot competitors](https://www.g2.com/products/chatwoot/competitors/alternatives)
- [Supportbench: migrating away from Freshdesk](https://www.supportbench.com/migrate-away-from-freshdesk-preserve-tickets-contacts-history/)
- [Octabyte: OS Freshdesk alternatives](https://blog.octabyte.io/posts/open-source-freshdesk-alternatives/)
- [Help Desk Migration: Freshdesk](https://help-desk-migration.com/freshdesk/)
- [DeepWiki: chatwoot/chatwoot](https://deepwiki.com/chatwoot/chatwoot)

Reddit search URLs were attempted but Reddit blocks NotebookLM's crawler (expected). HN threads covered most of the community signal.

## Key Findings

### 1. Chatwoot capability audit (community vs enterprise)

NotebookLM-validated against `enterprise/app/models/` in the cloned source. [[Chatwoot Enterprise License]] locks these:

| Feature | Community (MIT) | Enterprise | Notes |
|---|---|---|---|
| WhatsApp Cloud API + 360dialog | ✅ | ✅ | Native; see `app/services/whatsapp/providers/` |
| HSM template approval + sync | ✅ | ✅ | `template_processor_service.rb` |
| Round-robin assignment | ✅ | ✅ | Basic |
| Load-based / skills-based routing | ❌ | ✅ | `enterprise/app/models/agent_capacity_policy.rb` |
| Teams + inbox restriction | ✅ | ✅ | |
| **SLA policies** (FRT + resolution timers) | ❌ | ✅ | `enterprise/app/models/sla_policy.rb`, `sla_event.rb` |
| Macros / canned responses | ✅ | ✅ | `app/models/macro.rb` |
| Event-based automation rules | ✅ | ✅ | `app/models/automation_rule.rb`; enterprise overlay adds time-based |
| CSAT surveys | ✅ | ✅ | |
| Standard reporting dashboards | ✅ | ✅ | Agent, team, inbox, conversation volume |
| **Custom reporting dashboards** | ❌ | ✅ | |
| Custom attributes (contacts + conversations) | ✅ | ✅ | `custom_attribute_definition.rb` |
| **Custom roles / RBAC** | ❌ | ✅ | `enterprise/app/models/custom_role.rb` |
| **Audit logs** | ❌ | ✅ | `enterprise/app/models/enterprise/audit_log.rb` + per-model audit handlers |
| **SSO / SAML** | ❌ | ✅ | `enterprise/app/models/account_saml_settings.rb` |
| **Agent capacity / concurrency limits** | ❌ | ✅ | `agent_capacity_policy.rb`, `inbox_capacity_limit.rb` |
| Bot integration (webhook + API) | ✅ | ✅ | `app/models/agent_bot.rb` |
| Help center / KB portal | ✅ | ✅ | |
| Email channel | ✅ | ✅ | |
| Internal notes + mentions | ✅ | ✅ | |
| Tags / labels | ✅ | ✅ | |
| **Captain AI** (assistant, copilot, summaries) | ❌ | ✅ | `enterprise/app/models/captain/*.rb` — requires OpenAI credits |
| **Voice channel** | ❌ | ✅ (beta) | `enterprise/app/models/channel/voice.rb` |
| **Companies** (B2B segmentation) | ❌ | ✅ | `enterprise/app/models/company.rb` |
| **Article embeddings** (semantic KB search) | ❌ | ✅ | requires `pgvector` |

**Implication for Self-Hosted Organization:** The community-only option is NOT a real target. The enterprise-only option costs too much for what it delivers (the enterprise code is thin). **The pragmatic path is Community + a clean-room overlay built solo by Mohan with Claude Code as pair-programmer.** Full plan in [[chatwoot-community-build-plan]]: ~270 wall-clock hours of focused build to add SLA engine, audit logs (`audited` gem), custom roles (`rolify` + Pundit), agent capacity routing, and SAML SSO (`omniauth-saml` gem). Total enterprise Ruby code that needs reimplementing: ~1,600 LOC. Completely achievable solo with Claude Code in 8 focused weeks at ~30 hours/week.

### 2. Cost / TCO (3-year, 30 agents, 100K conv/mo)

Full breakdown in [[chatwoot-migration-decision-memo]]. Summary numbers (list pricing, confirm with sales for actual quotes):

| Option | License (30 seats) | Infra | Engineering FTE | WhatsApp BSP + Meta | Notes |
|---|---|---|---|---|---|
| **A. Freshdesk Omni Enterprise + Freshchat Enterprise** (current) | ~$109/agent/mo × 30 = $3,270/mo baseline; proactive + Freddy AI add-ons push this up | $0 | 0 | Meta WABA pass-through | Vendor-managed. Support quality is the complaint. |
| **B. Chatwoot Cloud Enterprise** | $99/agent/mo × 30 = $2,970/mo + Captain credits | $0 | 0 | Meta WABA pass-through | **Not viable — data sovereignty** |
| **C. Chatwoot Enterprise Self-Hosted** | $99/agent/mo × 30 = $2,970/mo | ~$275/mo AWS (c5.xlarge + RDS t3.medium Multi-AZ + ElastiCache + S3) | ~0.25 FTE | Meta WABA pass-through | **Recommended path** |
| **D. Chatwoot Community Self-Hosted (MIT only)** | $0 | ~$275/mo AWS | ~0.5 FTE + months of custom dev to replace SLA/audit/capacity | Meta WABA pass-through | **Not viable for healthcare ops** — missing SLA and audit logs |

Meta WhatsApp conversation fees are identical across all four options — they do not factor into the decision. Freddy AI sessions (Freshworks) and Captain AI credits (Chatwoot) both add usage-based costs; assume near-parity as a first order.

**Headline:** Option C saves on license alone ($0 to ~$300/agent savings depending on what Freshworks tier you're on + add-ons), and the savings scale with seat count. Engineering cost is the variable most likely to blow the model up — budget 0.25 FTE minimum, and treat "we'll do it in our spare time" as the #1 failure mode.

### 3. WhatsApp BSP migration (same number, same templates)

Confirmed from Meta's Embedded Signup docs, Freshdesk's own "migrate your WhatsApp number" article, and Chatwoot's `embedded_signup_service.rb`:

- You **can keep** the same WhatsApp phone number.
- You **can keep** your approved HSM templates — Chatwoot syncs them from Meta after the WABA is re-linked.
- **Constraint:** migration can only happen **between two WABAs within the same Meta Business Manager / Portfolio**. If Self-Hosted Organization's current Freshdesk WABA is owned by a separate Meta business account, you need to consolidate BMs first.
- **OTP cutover:** the actual switch happens on OTP verification. Window where number is "live on both" is small but non-zero — plan for an announced maintenance window.
- **What you lose:** active 24-hour session windows close; conversation history stays in Freshworks. You migrate **contacts** via CSV import, then the new number starts receiving messages against the existing contact graph.
- **Prereq:** disable 2FA on the WhatsApp business number temporarily (Meta requires it for the move), and make sure display name is "Approved" (not "Pending Review").
- **Cool-down:** Meta imposes soft rate limits on number changes. Avoid doing multiple moves in the same 7-day window.

### 4. Feature gaps vs Freshdesk

Ranked by business impact for Self-Hosted Organization:

| Freshdesk feature | Chatwoot equivalent | Engineering effort |
|---|---|---|
| **Dispatchr** (event-based ticket routing on create) | Native `automation_rule.rb` — direct equivalent | None |
| **Observer** (event-based on update) | Native `automation_rule.rb` with `on_update` trigger | None |
| **Supervisor** (time-based / stale ticket scanner) | **No native equivalent.** Build as external cron service calling Application API to list conversations + apply transitions. | 40–80h |
| **IntelliAssign** (bandwidth-aware routing) | Enterprise-only `agent_capacity_policy.rb` + `inbox_capacity_limit.rb` — rough parity | None if Enterprise |
| **Skills-based assignment** | Enterprise-only | None if Enterprise |
| **Freddy AI** (intent detection, reply suggest, bot sessions) | Captain AI (Enterprise + OpenAI credits) — rough parity | None if Enterprise |
| **Parent-child tickets** (sub-tasks) | **No native equivalent.** Emulate via custom attribute `parent_conversation_id` + UI link. No hierarchical UI. | 20h emulation, 80h+ real UI |
| **Approval workflows** (multi-step) | **No native equivalent.** Build via automation rules + custom attributes + agent bot intermediary. | 40h |
| **Field service management** | **No equivalent.** Not a Chatwoot use case. | Don't try |
| **Native phone / Freshcaller** | Voice channel is Enterprise-beta only. Otherwise Twilio Voice custom integration. | 80h+ |
| **Marketplace apps** (2000+) | Small but growing integration list. Custom integration effort per app. | Variable |
| **Solution articles versioning + approval** | Markdown help center, no versioning. | 40h if needed |

**Net:** Self-Hosted Organization's workflow is WhatsApp-centric; most Freshdesk power features (field service, phone, multi-channel routing) aren't in use today. The genuinely load-bearing gaps are: **Supervisor-equivalent time-based automation** (build it), **parent-child escalation** (emulate via custom attribute + agent bot).

### 5. Customisation and extensibility (source-verified)

From `config/routes.rb` (671 lines) and `db/schema.rb` (1323 lines):

- **API surface:**
  - **Platform API v1** (`/platform/api/v1/*`) — super-admin operations: account creation, user management, cross-account queries. Auth via Platform App API key.
  - **Application API v1** (`/api/v1/accounts/:account_id/*`) — full CRUD on conversations, contacts, messages, agents, inboxes, teams, custom_attribute_definitions, macros, automation_rules, custom_filters, webhooks, canned_responses, labels, agent_bots, integrations, campaigns, csat_survey_responses. Auth via `api_access_token` per user.
  - **Client API v1** (`/public/api/v1/*`) — widget/customer-facing for conversation creation from client side.
  - **v2 API** for reporting dashboards.
- **Webhook events** (from `app/listeners/webhook_listener.rb` — not read, from source tour): `conversation_created`, `conversation_updated`, `conversation_status_changed`, `conversation_typing_on/off`, `message_created`, `message_updated`, `webwidget_triggered`. Can subscribe per inbox or account-wide. HMAC signing via `WebhookSecretable` concern — a random `secret` is generated and stored, receivers verify the `X-Chatwoot-Signature` HMAC to prevent spoofing.
- **Agent bot framework:** `app/models/agent_bot.rb` defines bots as URL + outgoing events. Chatwoot sends conversation/message events to the bot URL; the bot responds via the Application API to send replies, toggle status, assign to agents. This is how the Freshchat-bot gets re-implemented — see [[chatwoot-migration-playbook]] for detail.
- **Custom channels:** `app/channels/` contains `ApplicationCable`. New messaging channels require a Ruby class in `app/models/channel/*` and a service in `app/services/*/incoming_message_service.rb`. This is a fork-level change, not a plugin. For Self-Hosted Organization this is NOT needed — stick with WhatsApp Cloud API.
- **Frontend:** Vue 3 + Vite + Pinia (new) and Vuex (legacy). Tailwind-based, `components-next/` for newer UI. No runtime plugin system — customisation means forking or overriding via a thin patch overlay.
- **License boundary:** MIT core + Chatwoot Enterprise License `enterprise/`. You can **read** enterprise code, modify for **dev/test**, but **cannot run modified enterprise code in production without an Enterprise subscription**. Any patches Self-Hosted Organization writes on the enterprise side become property of Chatwoot per the license terms.

**Customisation verdict:** API + webhook + agent-bot is a strong public surface. You do not need to fork for Self-Hosted Organization's use case. Plan to **maintain a thin overlay of patches on top of upstream** for cosmetic/branding changes only; everything else goes through the API.

### 6. Day-1 config export (full inventory in [[chatwoot-day1-export-map]])

**Freshdesk side — what you can pull:**

- **Bulk shortcut:** `POST /api/v2/account/export` — generates an **XML dump** containing tickets, full conversation history, solution articles, customer lists. This is the most reliable single-shot export.
- **Granular APIs:** `GET /api/v2/tickets`, `/api/v2/contacts`, `/api/v2/companies`, `/api/v2/agents`, `/api/v2/groups`, `/api/v2/ticket_fields`, `/api/v2/canned_responses`, `/api/v2/business_hours`, `/api/v2/sla_policies`, `/api/v2/solutions/*`, `/api/v2/surveys`.
- **Logic objects (not importable):** Dispatchr/Observer/Supervisor rules, SLA policies, business hours, ticket workflow rules — these must be **rebuilt manually** in Chatwoot. Export them via API for reference, diff them into Chatwoot automation rules + SLA policies + business hours config.

**Freshchat side — what you can pull:**

- **Reporting API:** `POST /reports/raw` with event type `Chat-Transcript` yields the complete interaction history. This is the richest export path for messages.
- **Standard APIs:** users, conversations (but single-conversation endpoint has known pagination limits — see the Freshworks community thread), agents, groups, channels, canned responses.
- **Not importable:** IntelliAssign bandwidth config (rebuild as Chatwoot agent capacity policy), bot stories (rebuild as Chatwoot agent bot flows or keep your existing Python bot and rewire it).

**Chatwoot side — what accepts imports:**

- Contacts via CSV upload (or API batch)
- Conversations + messages via Application API (you write a script)
- Canned responses via API (`POST /api/v1/accounts/:id/canned_responses`)
- Custom attributes via API
- Automation rules, SLAs (Enterprise), teams, inboxes — **manual configuration only** (no bulk import)

**Net:** there is no "one-click" migrator. Expect to write a Python/Ruby migrator service that reads Freshdesk/Freshchat APIs and writes into Chatwoot's Application API, with hand-coded mapping for statuses, priorities, custom fields, agents, teams. Help Desk Migration Service offers a paid SaaS for ticket/contact transfer if the custom-script cost is too high.

### 7. Production readiness at 100K conv/mo

- **Hardware:** Chatwoot docs say 4 CPU + 4 GB RAM supports 10K conv/day; 8 GB RAM supports 20K conv/day. At 100K/mo = ~3.3K/day, a single 8 GB node handles peak with headroom. **For HA**, run at least 2 web nodes + 2 Sidekiq workers, each 4 CPU / 8 GB, behind an ALB. Split web vs worker via `cwctl --web-only` / `--worker-only`.
- **Postgres:** **PostgreSQL 14+ required**, pgvector extension required from Chatwoot v4 onward. RDS db.t3.medium Multi-AZ is a starting point; expect to grow to db.m5.large if conversation count >500K/mo. Back up via RDS snapshots + hourly WAL archiving.
- **Redis:** 7.0+. Small — 100 MB starting. Use ElastiCache with AZ failover.
- **Sidekiq:** tune worker concurrency 10–25 per node. Watch queue latency on `default`, `mailers`, `integrations`, and `scheduled_jobs`. Sidekiq stalls are the #1 reported production failure when Redis runs out of memory or when a long-running job blocks the pool.
- **Object storage:** S3 for message attachments (images, voice notes from WhatsApp). CloudFront in front for read paths.
- **Backup — critical:** Back up the `.env` file (contains `ACTIVE_RECORD_ENCRYPTION` keys). **Losing these keys renders the database unreadable.** Include the encryption key in your secrets backup (AWS Secrets Manager recommended).
- **Observability:** native ENV-driven integrations for Datadog, New Relic, Scout APM, Elastic APM, and Sentry for error tracking. Enable `LOGRAGE_ENABLED=true` for structured logs. Ship logs to CloudWatch or ELK.
- **Rate limiting:** Chatwoot's own rate limits are configurable via ENV. WhatsApp-side throttling is Meta's problem — respect the messaging-tier rate limits (1K/10K/100K tier).
- **Common production failures reported in community:**
  1. Sidekiq stalls when Redis hits memory limit.
  2. WebSocket (wss) blocked by corporate firewalls / DPI.
  3. WhatsApp media "No content available" bugs in recent 4.x releases (template / token config error).
  4. Asset precompilation OOMs during upgrade — keep 1GB swap.
  5. pgvector missing at v4 upgrade → crash.
- **Upgrade risk:** monthly cadence. v3→v4 was breaking (pgvector). Plan a quarterly upgrade window; treat minor version bumps as normal maintenance.

### 8. Alternatives to Chatwoot

From G2 + eesel + OpenAlternative comparison articles in the sources:

| Tool | WhatsApp story | License | Parity with Chatwoot | Verdict for Self-Hosted Organization |
|---|---|---|---|---|
| **Zammad** | Decent via Twilio integration | AGPL | Closest feature parity incl SLA, has Elasticsearch search | Strong alternative. AGPL is spicier than MIT. |
| **FreeScout** | Weak | MIT | Much smaller — email helpdesk first | Skip |
| **UVdesk** | Weak | MIT | PHP/Symfony, less active | Skip |
| **OsTicket** | None | GPLv2 | Email only | Skip |
| **Rocket.Chat Omnichannel** | Via Rocket.Chat apps | MIT | Team chat first, bolted-on helpdesk | Skip |
| **Tiledesk** | Decent | MIT | Conversational-AI focused | Consider for AI layer, not primary |
| **Typebot** | Decent flow builder | AGPL | Not a helpdesk — pair with one | Skip standalone |
| **Erxes** | Weak coverage in sources | AGPL | Omnichannel, less active | Skip |

**Only real alternatives:** Chatwoot and Zammad. Chatwoot has the strongest WhatsApp story (native Cloud API + embedded signup). Zammad has deeper ticketing primitives and free SLA, but weaker messaging focus. **Stick with Chatwoot for a WhatsApp-first shop.**

### 9. Case studies and community signals

- **Positive:** "We switched from Front to Chatwoot 3 months ago, self-hosted on our infrastructure" (HN 32982485) — positive experience, praise for API/Vue extensibility and cost savings.
- **Chatwoot 4.0 announcement (HN 43840012, Apr 2025):** Chatwoot rebuilt for scale, some deployments handle 200M+ messages.
- **Negative:** "Self-hosted, fell constantly" — one-off report, no details on config. Correlation with undersized hardware or missing 1 GB swap.
- **Negative:** Zendesk migration failed in 2020 due to email conversation continuity bugs. Old — email continuity has since been rewritten.
- **Rough edges:** Meta app review for Facebook/Instagram integrations is a pain (irrelevant for Self-Hosted Organization — WhatsApp only). Mobile app needs revamp. Browser notifications inconsistent.

### 10. Risks ranked for Self-Hosted Organization

From most to least severe:

1. **Engineering burden underestimate** — "open source is free" trap. Self-hosted Chatwoot absolutely needs a named owner (0.25–0.5 FTE). Without one, fell-constantly scenario. **Severity: high.**
2. **Rewriting freshchat-bot** — the existing Python bot's business logic against Freshchat webhook format needs to be rewired against Chatwoot's agent-bot webhook contract. Logic itself ports; glue layer is new. Estimate: 80–160h. **Severity: high.**
3. **Compliance audit-trail dependency** — DPDP/healthcare ops require audit logs on agent access to PHI. This forces Enterprise license. Budget accordingly. **Severity: high.**
4. **Cutover downtime on WhatsApp number** — planned but non-zero; customer messages could land on either end during a tight window. **Severity: medium. Mitigation: scheduled maintenance window, clear external comms.**
5. **Feature drift: time-based automation** — Freshdesk Supervisor has no native equivalent. Self-Hosted Organization uses this heavily? Unknown — check before cutover. **Severity: medium until confirmed.**
6. **pgvector + upgrade path** — v4+ requires pgvector. One-time setup pain. **Severity: low.**
7. **Vendor lock-in to Chatwoot Enterprise** — once you depend on SLAs, audit, custom roles, switching away is expensive. Same risk exists with Freshworks today. **Severity: low** (you already have this risk).
8. **UI retraining for 30 agents** — one-time productivity dip. **Severity: low.**
9. **Mobile app gaps** — affects agents who work on phones. Unlikely at Self-Hosted Organization (desk-bound ops). **Severity: low.**

## Contradictions in sources

- **"Runs fine at 100K/mo" vs "fell constantly":** the difference is hardware sizing and ops discipline. Resolution: the sources agree that Chatwoot scales *if* you run the recommended topology and budget ops attention. It does not scale if you deploy on a t2.micro and leave it.
- **"Open source = free" vs Enterprise paywall:** widely-repeated meme contradicts the actual `enterprise/LICENSE` file. Resolution: Chatwoot is open-core. Community is free MIT. Enterprise is paid BSL-style. For healthcare use cases you need Enterprise.
- **Fazer-ai fork adds WhatsApp Baileys provider:** Baileys is a reverse-engineered WhatsApp Web library — **not allowed for business use under Meta ToS**. Flag as grey-area, ignore for Self-Hosted Organization. Z-API is a legit third-party BSP but Brazilian-only.

## Open Questions

1. **Actual Freshworks spend** — pull last 12 months of invoices. The TCO math in [[chatwoot-migration-decision-memo]] uses list pricing; real savings depend on negotiated rates.
2. **Current Freshdesk tier** — Growth, Pro, or Enterprise? Feature gap analysis assumes Pro/Enterprise.
3. **How much automation logic lives in Freshdesk Supervisor rules?** — export them via API, count them, decide if building a custom time-based service is a blocker.
4. **Does Self-Hosted Organization use Freshdesk's field service or phone channels?** If yes, Chatwoot is not a full replacement.
5. **Meta Business Manager topology** — is the Freshdesk WABA in the same BM account as Self-Hosted Organization's other Meta properties? If not, consolidate first.
6. **Historical data retention policy** — how much Freshdesk history needs to come over? 3 months? 1 year? All of it? Drives migrator effort.
7. **Which 30 agents are most comfortable with change?** — pick first-wave migrants for shadow testing.
8. **HIPAA / DPDP legal sign-off** on AWS region + Chatwoot Enterprise audit-log mechanism — legal should review `enterprise/app/models/enterprise/audit_log.rb` and the per-model audit hooks.

## Fork ecosystem note

Chatwoot upstream: 28.5K stars, 6,857 forks, 1,085 open issues, v4.12.1 latest release (Mar 2026).

Most starred active fork is [[fazer-ai/chatwoot]] (120 stars, 293 commits ahead / 78 behind upstream). Adds:
- Internal agent chat system (Slack/Discord-style DMs, channels, reactions, typing)
- Baileys WhatsApp provider (**grey area, do not use for business**)
- Z-API Brazilian WhatsApp provider
- WhatsApp group conversations
- Scheduled messages with recurrence
- pt-BR transactional email i18n
- LID/phone_number contact consolidation

None of the top forks add SLA, audit logs, or custom roles — those stay behind enterprise license and no community is willing to reimplement them from scratch.

**Recommendation:** Do NOT adopt a fork. Contribute patches upstream where possible. Keep a thin branch overlay for Self-Hosted Organization branding and any unmerged bug fixes, rebased weekly.

## Related

- [[chatwoot-migration-decision-memo]] — scored decision with recommendation
- [[chatwoot-community-build-plan]] — **primary recommendation:** Community + overlay build plan with engineering estimates per feature
- [[chatwoot-migration-playbook]] — 8-week cutover plan
- [[chatwoot-day1-export-map]] — full export API inventory for Freshdesk + Freshchat
- [[freshchat-bot]] — existing Python bot, needs rewiring
- [[Self-Hosted Organization]] — project context
- [[WhatsApp Business API]]
- [[Chatwoot]]
- [[Freshdesk]]
- [[Freshchat]]

## Artifacts

NotebookLM query transcripts saved at `/tmp/chatwoot-bundles/q*.txt` and source bundles at `/tmp/chatwoot-bundles/chatwoot-*.md`. Will be promoted to `research/artifacts/chatwoot-migration/` alongside mind map + slide deck + audio overview generated by NotebookLM.
