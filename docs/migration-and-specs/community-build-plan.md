---
date: 2026-04-12
type: research
status: active
tags: [research, chatwoot, community-edition, build-plan, engineering, NorthstarOps]
source: "[[chatwoot-migration-from-freshworks]] + chatwoot source code at claude projects/Self-Hosted Organization/chatwoot/enterprise/"
notebook_id: 8d1fb9e5-8ebe-45a7-a2af-f6c46ed8c37a
parent: "[[chatwoot-migration-from-freshworks]]"
---

# Chatwoot Community Edition — Build What's Missing

**The Enterprise License math doesn't add up for Self-Hosted Organization.** This note lays out the alternative: run Chatwoot Community (MIT) and build the healthcare-critical features yourself as an open-source overlay. Companion to [[chatwoot-migration-from-freshworks]], [[chatwoot-migration-decision-memo]], [[chatwoot-migration-playbook]].

## The re-framing

Chatwoot Enterprise License ($99/agent/month list) covers features that, when inspected in the cloned `enterprise/` directory, total about **1,600 lines of backend Ruby** for the ones Self-Hosted Organization actually needs (SLA, audit, custom roles, agent capacity, SAML). That is tiny. The heavy lifting — conversation model, inbox framework, WhatsApp service, automation rule engine, macro engine, webhook framework, agent bot contract — is in the MIT community core. Enterprise layers thin vertical features on top.

For 30 agents over 3 years, paying Chatwoot Enterprise = ~$107K in license fees. For roughly one-third of that spend you can **own** the missing features forever by building a clean-room overlay on Community Edition.

## What Community actually gives you (recap)

The MIT `app/` directory already includes, based on the source tour:

- WhatsApp Cloud API + 360dialog + Baileys channel implementations
- HSM template sync, template processor, incoming message service
- Conversation, contact, message, inbox, team, account models
- Agent + admin role system (Pundit-based)
- Macros, canned responses
- Automation rules (event-based: `conversation_created`, `conversation_updated`, `message_created`)
- Custom attributes on contacts + conversations
- Custom filters
- Webhooks with HMAC signing (`WebhookSecretable` concern)
- Agent bot framework with webhook contract
- CSAT surveys (basic)
- Reports: agent, team, inbox, conversation volume
- Help Center portal (markdown KB)
- Email channel
- Internal notes + mentions
- Tags / labels
- Campaigns

This is roughly 80% of what Freshdesk+Freshchat Enterprise offers for Self-Hosted Organization's actual usage patterns. The remaining 20% is what we build.

## What's missing and what each item costs to reimplement

Reviewed by grepping `enterprise/app/` of the cloned Chatwoot source. LOC counts are for the enterprise implementation — your clean-room version will be similar size.

### 1. SLA policies + applied SLAs + SLA events

**What's in enterprise:** `enterprise/app/models/sla_policy.rb` (36 lines), `sla_event.rb` (87 lines), `applied_sla.rb` (77 lines), `services/sla/evaluate_applied_sla_service.rb` (107 lines), `jobs/sla/*` (26 lines), `controllers/api/v1/accounts/sla_policies_controller.rb` (32 lines), `applied_slas_controller.rb` (70 lines). Frontend: Vue views for SLA config, SLA breach indicator on conversation list. **Enterprise total: ~435 backend LOC + ~800 frontend LOC.**

**What it does:** Define response-time and resolution-time targets per priority/inbox. Apply them to conversations. Emit events when breached. Track history for reporting.

**Clean-room build (MIT):**

- **Data model (~100 LOC + migration):**
  - `SlaPolicy` — name, first_response_time_threshold, next_response_time_threshold, resolution_time_threshold, business_hours (ref), applies_to_team_id, applies_to_inbox_id
  - `AppliedSla` — conversation_id, sla_policy_id, sla_status (active/hit/missed), first_response_met_at, resolution_met_at
  - `SlaEvent` — applied_sla_id, event_type (frt_breached / nrt_breached / resolution_breached), created_at
- **Service (~150 LOC):** `Sla::EvaluateService` — runs every 5 min via Sidekiq cron, walks active AppliedSla records, computes elapsed time respecting business hours, updates status, fires webhook if breached.
- **Controller + routes (~80 LOC):** REST endpoints for admin to CRUD SLA policies, read applied SLAs per conversation.
- **Conversation hook (~30 LOC):** `Conversation` after_create → create AppliedSla if a matching SlaPolicy exists.
- **Frontend (~500 LOC Vue):** SLA config page in Settings, SLA badge on conversation card, breach alert banner, SLA report widget.
- **Business-hours model (~60 LOC + migration):** timezone-aware weekly schedule with holidays.

**Effort: 180–240 engineering hours.** Most complexity is business-hours math and correctly pausing timers during non-working hours.

**Gems to consider:** `business_time` (MIT) for business-hours math. `sidekiq-cron` for scheduling.

### 2. Audit log

**What's in enterprise:** `enterprise/app/models/enterprise/audit_log.rb` + `enterprise/app/models/enterprise/audit/*.rb` (14 lines each for account, user, inbox, team, macro, automation_rule, agent_bot, conversation, webhook, account_user, team_member, inbox_member) + `controllers/api/v1/accounts/audit_logs_controller.rb` (30 lines). **Enterprise total: ~220 LOC.**

**What it does:** Per-model Rails callbacks that snapshot before/after state on create/update/delete. Store in `audit_logs` table. Expose via admin API.

**Clean-room build (MIT) — the easy path:**

- **Gem:** `audited` (`collectiveidea/audited`, MIT license) — a mature Rails gem that handles model auditing.
- **Integration (~40 LOC):**
  - Add `audited` to Gemfile
  - `has_associated_audits` on models you care about: `Account`, `User`, `AccountUser`, `Inbox`, `Team`, `Macro`, `AutomationRule`, `AgentBot`, `Webhook`, `SlaPolicy` (your new one).
  - Migration for `audits` table (gem provides generator).
  - Custom controller in `app/controllers/api/v1/accounts/audit_logs_controller.rb` to expose audits via API with account-scoped Pundit policy.
  - Frontend (~200 LOC Vue): Settings → Audit Log page with filters by user/date/model.

**Effort: 40–60 engineering hours.**

**Legal safety:** `audited` is widely used by production Rails apps, MIT licensed, no attribution issue.

### 3. Custom roles (RBAC beyond Agent/Admin)

**What's in enterprise:** `enterprise/app/models/custom_role.rb` + role-aware Pundit policies. Includes things like billing-only, escalation-lead, read-only auditor. **Enterprise total: ~250 LOC across models + Pundit extensions.**

**Clean-room build (MIT):**

- **Gem:** `rolify` (`rolify/rolify`, MIT) + extend existing Pundit policies.
- **Data model (~50 LOC + migration):**
  - `Role` model from rolify
  - Add `has_many :roles` on `AccountUser` (not `User` directly, because roles are per-account)
  - `Permission` — optional explicit permission list if you want fine-grained (read_conversation, write_conversation, manage_inbox, etc.)
- **Pundit policy updates (~150 LOC):**
  - Override existing policies to check custom role → permission mapping
  - Default roles seeded: agent (write own), admin (full), billing_only (read-only + billing), escalation_lead (full + assign across teams), auditor (read-only)
- **Frontend (~250 LOC Vue):**
  - Settings → Roles page to CRUD custom roles
  - User profile page to assign roles

**Effort: 60–100 engineering hours.** The risk is Pundit policy coverage — you must audit every existing policy file and adapt.

### 4. Agent capacity / load-based routing

**What's in enterprise:** `enterprise/app/models/agent_capacity_policy.rb`, `inbox_capacity_limit.rb`, `services/enterprise/auto_assignment/capacity_service.rb` (25 lines). **Enterprise total: ~180 LOC.**

**What it does:** Define max concurrent conversations per agent per inbox. Auto-assignment picks the agent below capacity with the lowest current load.

**Clean-room build (MIT):**

- **Data model (~40 LOC + migration):**
  - `CapacityPolicy` — agent_id, inbox_id, max_open_conversations
  - Or simpler: add `max_concurrent_conversations` column to `InboxMember` directly
- **Service (~60 LOC):**
  - `AutoAssignment::CapacityAwareService`
  - When a new conversation needs assignment, query: `InboxMember.where(inbox_id: inbox_id).joins(agent: :open_conversations).group(:user_id).having('COUNT(conversations.id) < capacity').order('COUNT(conversations.id) ASC').first`
  - Fall through to round-robin if all at capacity
- **Hook into existing auto-assignment (~20 LOC):**
  - Chatwoot's `RoundRobinHandler` service gets a new sibling `CapacityAwareHandler`
  - Inbox config flag chooses between them
- **Frontend (~150 LOC Vue):** Inbox settings → Assignment strategy dropdown + per-agent capacity input

**Effort: 60–80 engineering hours.** Low risk. This is one of the cleanest-to-build features.

### 5. SAML / SSO

**What's in enterprise:** `enterprise/app/models/account_saml_settings.rb`, `services/enterprise/saml_user_builder.rb`, `config/initializers/omniauth_saml.rb` (47 lines). **Enterprise total: ~200 LOC.**

**Clean-room build (MIT):**

- **Gem:** `devise-saml-authenticatable` (MIT) or `omniauth-saml` (MIT).
- **Integration (~40 LOC):**
  - Add gem to Gemfile
  - Devise config to include `:saml_authenticatable`
  - `Account` has_one `saml_setting` (sp_entity_id, idp_sso_target_url, idp_cert_fingerprint, attribute_statements)
  - Callback path route
- **Frontend (~150 LOC Vue):** Settings → SSO page with SAML metadata upload.

**Effort: 40 engineering hours.**

### 6. Time-based automation (Supervisor-equivalent)

**What's missing in community AND enterprise** (enterprise has `after_duration` on some automation rules but the Freshdesk Supervisor model of "scan stale tickets every 15 min" is not a first-class citizen).

**Clean-room build:**

- **Data model (~30 LOC + migration):**
  - `ScheduledRule` — name, conditions (jsonb), actions (jsonb), check_interval_minutes, enabled
- **Service (~100 LOC):**
  - `ScheduledRules::EvaluateJob` — Sidekiq cron every 5 min
  - Walks each enabled rule, evaluates conditions against `Conversation.where(condition)`, applies actions
- **Controller + frontend (~200 LOC):** CRUD UI for scheduled rules.

**Effort: 60–100 engineering hours.**

### 7. Optional enterprise features Self-Hosted Organization does NOT need

Skip these entirely:

- **Captain AI** — you already have `freshchat-bot` doing domain-specific business logic. Captain replaces general-purpose reply suggestion, which you can live without.
- **Voice channel** — WhatsApp only.
- **Companies** — B2C patients, not B2B accounts.
- **Article embeddings (pgvector KB search)** — use external search or plain ILIKE queries at 100K/mo scale.

**Saves:** ~400 LOC of reimplementation + ongoing AI cost.

## Total engineering estimate (human-only baseline)

| Component | Human hours | Notes |
|---|---:|---|
| SLA engine (most complex) | 200 | Clean-room, business hours math, Vue UI |
| Audit log via `audited` gem | 50 | Low risk, mature gem |
| Custom roles via `rolify` + Pundit | 80 | Must audit every policy file |
| Agent capacity routing | 70 | Cleanest to build |
| SAML SSO via `omniauth-saml` | 40 | Gem handles the hard parts |
| Time-based automation (optional) | 80 | Only if Freshdesk Supervisor rules are load-bearing |
| Testing, integration, code review | 80 | Include in every phase |
| **Total one-time human build** | **~600 hours** | At $75/h India mid-senior = **$45,000** |

Plus standard migration engineering per [[chatwoot-day1-export-map]]: **350 hours = $26,250**.

**Combined Year 1 human engineering: $71,250** (migration + enterprise-feature build). Amortise over useful life.

## Claude Code-assisted build estimate

The 600-hour figure above assumes a senior Rails engineer typing every line. With **Claude Code (Opus 4.6) pair-programming** the build, the wall-clock time drops dramatically — but **does not eliminate** the need for senior review, security audit, and integration testing. Below is the realistic split.

### Per-feature breakdown with Claude Code

| Component | Human-only hrs | Claude Code hrs | Human-review hrs | Total wall-clock | Notes |
|---|---:|---:|---:|---:|---|
| **SLA engine** | 200 | 30 | 40 | **70** | Claude generates models, migrations, service, controller, Vue UI in passes. Heavy human review on time-math edge cases (DST, business-hours pause, breach idempotency). Test suite drafted by Claude, validated by human. |
| **Audit log via `audited` gem** | 50 | 5 | 10 | **15** | Mostly gem config + sprinkling `audited` in models + a Vue table. Claude one-shots most of it; human reviews the Pundit scoping. |
| **Custom roles via `rolify` + Pundit** | 80 | 15 | 30 | **45** | Claude is good at the model + UI scaffolding. **Human review is non-negotiable** on every Pundit policy file — security risk is too high for full delegation. Mandatory pen-test pass. |
| **Agent capacity routing** | 70 | 10 | 15 | **25** | Cleanest delegation candidate. Claude writes the service + tests; human validates the SQL query plan and assignment fairness. |
| **SAML SSO via `omniauth-saml`** | 40 | 8 | 12 | **20** | Gem-driven. Claude scaffolds Devise + OmniAuth + UI; human tests against actual IdP (Google Workspace). |
| **Time-based automation (optional)** | 80 | 15 | 20 | **35** | Claude builds the model + Sidekiq cron + UI. Human validates each ported Supervisor rule. |
| **Testing, integration, security pass** | 80 | 20 | 40 | **60** | Claude writes test boilerplate; human writes adversarial security tests + performs the mandatory Pundit security review. |
| **Per-week upstream rebase + Claude-assisted conflict resolution** | n/a | included | 4/week | n/a | Ongoing — not in one-time total. |
| **TOTAL one-time build** | **~600** | **~103** | **~167** | **~270 wall-clock hours** | |

### What this really means

- **Wall-clock total: ~270 hours** (Claude + human review combined) instead of ~600.
- **Human attention required: ~167 hours** of senior Rails review + security audit + IdP integration. This cannot be skipped or delegated. Mohan must be in the loop on every PR — Claude Code is a typist, not the engineer of record.
- **Claude Code time: ~103 hours of active pair-programming** distributed across 6–8 weeks. At a normal Claude Code throughput of 4–6 productive hours per Claude session, that is roughly **20–25 sessions** spread across the build.
- **Cost calculation:**
  - Human review: 167 hrs × $75/h ≈ **$12,500**
  - Claude Code API/usage cost: at typical Opus 4.6 token rates for code-heavy sessions, ~$30–60 per productive session × 25 sessions ≈ **$750–1,500**
  - **Total Claude-assisted build cost: ~$13,000–14,000** vs $45,000 human-only
  - **Savings: ~$31,000 (70% cheaper)**
- **Migration scripts** (the 350-hour data import work) gets a similar speedup with Claude Code: realistic ~120 wall-clock hours (40 Claude + 80 human review). Cost ~$6,500 vs $26,250 human-only.

### Recalculated 3-year TCO — solo Mohan + Claude Code (RECOMMENDED PATH)

Mohan is already on the Self-Hosted Organization payroll, so his time appears as opportunity cost only. The **cash** cost is essentially infra + Claude Code API.

| Line item | Year 1 | Year 2 | Year 3 | 3-year total |
|---|---:|---:|---:|---:|
| License | $0 | $0 | $0 | **$0** |
| AWS infra (EC2 + RDS Multi-AZ + ElastiCache + S3 + CloudFront + ALB) | $4,800 | $4,800 | $4,800 | **$14,400** |
| Claude Code API — overlay build (~25 sessions × ~$50) | $1,500 | — | — | **$1,500** |
| Claude Code API — migration scripts (~10 sessions × ~$50) | $500 | — | — | **$500** |
| Claude Code API — ongoing maintenance, rebases, bug fixes | $1,000 | $1,000 | $1,000 | **$3,000** |
| **Cash subtotal** | **$7,800** | **$5,800** | **$5,800** | **$19,400** |
| Mohan opportunity cost (0.6 FTE Year 1, 0.15 FTE Years 2–3 @ $50K loaded) | $30,000 | $7,500 | $7,500 | **$45,000** |
| **All-in subtotal** | **$37,800** | **$13,300** | **$13,300** | **$64,400** |

### Updated 3-year comparison

| Option | 3-year cash | 3-year all-in | Vs Freshworks |
|---|---:|---:|---:|
| Freshworks status quo | $175,320 | $175,320 | baseline |
| Chatwoot Enterprise Self-Hosted (paid licence) | $182,472 | $182,472 | +$7K worse |
| Chatwoot Community + 4-person human team build | $175,650 | $175,650 | ~parity |
| Chatwoot Community + Claude-assisted small team build | $118,900 | $118,900 | −$56K |
| **Chatwoot Community + solo Mohan + Claude Code (RECOMMENDED)** | **$19,400** | **$64,400** | **−$156K cash / −$111K all-in** |

**The solo + Claude Code path is the cheapest by a wide margin.** Cash savings vs Freshworks: **~$156K** over 3 years. All-in savings (charging Mohan time at full opportunity): **~$111K** over 3 years. Year 2+ steady state cash is ~$6K/year vs Freshworks $58K/year — a 90% reduction in OPEX.

### Important caveats (solo + Claude Code)

1. **Claude Code does not replace Mohan.** Mohan still owns architecture, security review, IdP integration, the rebase-conflict resolution playbook, and the call-the-shot decisions during cutover. Claude is a typist + test generator + rebase helper.
2. **Pundit security review is non-negotiable.** Claude can help find issues but cannot certify the absence of privilege-escalation paths. Schedule a third-party pen-test for the custom roles surface before cutover.
3. **SLA time-math is where the maintainer's review pays for itself.** Business hours, DST, holiday calendars, multi-day pause, breach idempotency — Claude gets 90% right and the last 10% takes a careful human. Budget extra Mohan attention here.
4. **Claude Code session productivity varies.** A productive session is 4–6 hours of focused work; a chaotic session is half that. The 25-session estimate assumes a disciplined operator (Mohan) running Claude Code with clear specs, not exploratory prompting.
5. **Bus factor of 1.** Mohan is the entire engineering team. Mitigate with daily commits, ADRs in `OVERLAY.md`, retained Claude Code transcripts, and an identified backup engineer on standby.
6. **Burnout risk is real.** Hard cap at ~50 hrs/week for Mohan. Buffer Weeks 9–10 in the timeline. CX team owns agent training. Mandatory weekend break before cutover.
7. **Test coverage is the safety net.** Every Claude-generated module ships with tests. Don't merge anything without tests passing AND Mohan reading the test list to confirm coverage matches intent.
8. **The migration script side benefits more from Claude than the overlay.** Data transformation code is the sweet spot for Claude Code: well-defined inputs, well-defined outputs, repetitive patterns.

### How to actually run the build with Claude Code (solo cadence)

- **Morning Mohan-driven Claude Code session** (3–4 hours): load a focused spec for one task into a fresh Claude Code conversation. Pair-program. End with tests passing locally + a draft commit.
- **Midday Mohan review pass** (1–2 hours): read every line Claude generated, look for security holes, refactor, write the ADR snippet for `OVERLAY.md`. Merge to `community-overlay`.
- **Afternoon track-switch block** (2–3 hours): infra, migration scripts, bot rewrite, soak-test results — manual verification, debugging, documentation. Lower Claude usage.
- **End of day** (15 min): tick playbook checklist, push, daily log to `daily/YYYY-MM-DD.md`.
- **Weekly self-check** (Friday, 30 min): Review velocity vs the 8-week plan. Adjust scope if slipping. Update [[chatwoot-migration-1pager]] status field if leadership-visible status has changed.
- **Pre-cutover full audit** (Week 6, 1 day): read every overlay file end-to-end, not just the diffs. This is the last chance to catch quiet bugs.

### What Claude Code is NOT good at here

- **Negotiating with Meta over WABA migration constraints.** Mohan only.
- **Reading the Chatwoot Enterprise license and making a legal call.** Legal counsel only.
- **Convincing 30 agents to learn a new UI.** CX coordinator + Mohan only.
- **Making the call when the cutover rollback trigger fires.** Mohan + cutover buddy only.
- **Guessing the right priority thresholds for SLA policies.** Needs Self-Hosted Organization's domain knowledge — Mohan only.
- **Owning the project narrative for leadership updates.** Mohan only.

### Bottom line

**Solo build with Claude Code:** ~270 wall-clock hours of focused work distributed across 8 weeks (with Weeks 9–10 buffer), ~$19K in cash spend over 3 years, ~$64K all-in including Mohan opportunity cost. Same engineering quality as the team-built path, **provided** Mohan does the review work, the Pundit security audit is taken seriously, the bus-factor backup is on standby, and burnout risk is actively managed. **Saves ~$156K cash vs Freshworks status quo over 3 years**, with the savings compounding from Year 2.

## 3-year TCO comparison — historical alternatives (kept for context)

The team-built TCO models below are kept for reference. The recommended path is the solo Mohan + Claude Code model in the section above.

### Reference: 4-person human team build

| Line item | Year 1 | Year 2 | Year 3 | 3-year total |
|---|---:|---:|---:|---:|
| License | $0 | $0 | $0 | **$0** |
| AWS infra | $4,800 | $4,800 | $4,800 | **$14,400** |
| DevOps FTE (0.4 — multi-person team) | $24,000 | $24,000 | $24,000 | **$72,000** |
| One-time build: enterprise-equivalent features (human-only) | $45,000 | — | — | **$45,000** |
| One-time build: migration scripts (human-only) | $26,250 | — | — | **$26,250** |
| Maintenance (0.1 FTE) | $6,000 | $6,000 | $6,000 | **$18,000** |
| **Subtotal** | **$106,050** | **$34,800** | **$34,800** | **$175,650** |

### All-options comparison (3-year)

| Option | 3-year total | Notes |
|---|---:|---|
| Freshworks status quo | $175,320 | List pricing; real spend often higher with add-ons |
| Chatwoot Enterprise Self-Hosted (paid licence) | $182,472 | License lock-in |
| Chatwoot Community + 4-person human team build | $175,650 | Reference only — not Self-Hosted Organization's path |
| Chatwoot Community + small team + Claude Code | $118,900 | Reference only |
| **Chatwoot Community + solo Mohan + Claude Code (RECOMMENDED)** | **$19,400 cash / $64,400 all-in** | **Saves $156K cash / $111K all-in vs Freshworks** |
| Chatwoot Community raw (no build) | $14,400 (but unusable) | Missing audit log = no DPDP sign-off |

**Headline:** With Claude Code in the loop and Mohan as the sole engineer, this path is **dramatically** cheaper than every other option — the only competitive path is Community raw, which is blocked by compliance.

The real question is: "Is ~270 wall-clock hours of solo Mohan + Claude Code work worth **$52K/year cash savings forever** starting Year 2?" For Self-Hosted Organization the answer is obviously yes — Mohan is already on payroll and Claude Code is already in his toolkit.

## Legal posture (clean-room implementation)

Chatwoot Enterprise License text:

> Notwithstanding the foregoing, you may copy and modify the Software for development and testing purposes, without requiring a subscription. You agree that Chatwoot and/or its licensors (as applicable) retain all right, title and interest in and to all such modifications.

**What this means:**

- You CAN read `enterprise/app/*` for reference during dev.
- You CANNOT run modified enterprise code in production without a subscription.
- Any patches to enterprise code become Chatwoot's IP (you don't own them).
- Writing **new** code that sits in `app/` (not `enterprise/`) is entirely yours under MIT.

**Safe pattern for Self-Hosted Organization:**

1. Remove the `enterprise/` directory entirely from your deployed Community build (or never clone it into prod images). Use Community-only tree.
2. Use MIT-licensed gems (`audited`, `rolify`, `omniauth-saml`, `business_time`) where possible.
3. Write fresh Ruby/Vue code for the gaps — don't cargo-cult table schemas or API shapes from enterprise. Design your own.
4. Commit everything to a **private fork** of Chatwoot community. Keep a rebase strategy: weekly `git pull upstream main`, resolve conflicts in your overlay.
5. Contribute bug fixes upstream to reduce rebase burden.
6. Do NOT publish your overlay as "Chatwoot Enterprise for free" — that's a trademark and potentially license issue. Keep it private to Self-Hosted Organization.

**What to avoid:**

- Copy-pasting enterprise source code into your overlay.
- Running a mixed CE+EE instance in prod without paying for EE.
- Claiming public parity with Chatwoot Enterprise.

**If you want extra caution:** have Self-Hosted Organization's legal counsel review the overlay structure before going live. Most likely outcome: "this is fine, you're writing new MIT code on top of the MIT core."

## Engineering team shape (recommended: solo + AI)

**Recommended team for Self-Hosted Organization:**

- **Mohan** — sole engineer. Owns architecture, security, integration, deploy, cutover. ~30 focused hours/week across 8 weeks (with Weeks 9–10 buffer), dropping to ~0.15 FTE for ongoing maintenance.
- **Claude Code (Opus 4.6)** — pair-programming + test generation + rebase conflict assist. Approximately 25 productive sessions across the build at ~$50/session API cost.
- **CX/ops coordinator** — owns 30-agent training and parallel-live coordination during Weeks 5–8. No engineering work.
- **Cutover-weekend buddy** — second pair of eyes during Saturday cutover. No engineering.
- **Compliance/legal counsel** — Week 0 sign-off, Week 3 audit log review, Week 7 cutover go/no-go.
- **Backup engineer on standby** — bus-factor mitigation in case Mohan is unavailable >5 days. Reads `OVERLAY.md` cold and can pick up where Mohan left off.

**Alternative team shapes (kept for historical context — not recommended for Self-Hosted Organization):**

- *4-person human team:* 1 senior Rails lead + 1 mid Vue + 1 DevOps + 1 code reviewer. ~$45K build + $72K FTE over 3 years. Use only if Mohan is not available.
- *Small team + Claude Code:* 1 Rails lead + Claude Code, with Vue/SRE/bot pulled in part-time. ~$14K build + $72K FTE. Sweet spot for orgs with 1 engineer who is NOT also doing operations.

If Mohan cannot commit ~30 hours/week or the bus-factor concern is unacceptable, fall back to Chatwoot Enterprise Self-Hosted ($182K/3yr) — still cheaper than Freshworks status quo when add-ons are included.

## Risks specific to the solo + Claude Code build-it-yourself path

| Risk | Severity | Mitigation |
|---|---|---|
| **Bus factor of 1 — Mohan unavailable mid-build** | **High (top risk)** | Daily commits, ADRs in `OVERLAY.md`, retained Claude Code transcripts as documentation. Backup engineer on standby. Project pauses cleanly at next phase boundary if Mohan is out >5 days. |
| Mohan burnout from solo intensity | High | Hard cap at 50 hrs/week. Mandatory weekend break before cutover. CX team owns agent training. Buffer Weeks 9–10 absorb slip. |
| SLA engine edge cases (timezone math, DST, public holidays) | High | Use `business_time` gem + Claude-generated test suite. Mohan validates edge cases manually on shadow data. |
| Pundit policy coverage gap allowing privilege escalation | High | Mohan reads every modified policy file end-to-end. Mandatory third-party pen-test before cutover. |
| Claude Code generates subtle bugs that pass tests | Medium-High | Mohan reviews every PR. Adversarial test cases written by Mohan, not Claude. Pre-cutover Week 6 full overlay-file audit. |
| Upstream breaking changes forcing frequent rebases | Medium | Keep overlay thin. Upstream small bug fixes. Rebase weekly not quarterly. Claude Code helps resolve conflicts. |
| `audited` gem performance at scale | Medium | 100K conv/mo = ~30 audit writes/sec peak. Well within `audited` gem limits. Index the audits table. |
| SAML interop edge cases with IdP | Medium | Test with actual Self-Hosted Organization IdP (likely Google Workspace SAML) before cutover. |
| Claude Code session productivity variance | Low-Medium | Mohan operates with focused specs per session, not exploratory prompting. Track session productivity weekly. |
| Build slips past Week 3 of the playbook | Medium | Fall back to "Community without time-based automation sidecar" if Supervisor rules are not load-bearing. Buffer Weeks 9–10 absorb slip without compression. |
| You end up owning a small fork of Chatwoot forever | Low | That IS the deal. Budget 0.15 FTE maintenance and move on. Mostly handled by weekly Claude-assisted rebases. |

## Decision tree

```
Start: Self-Hosted Organization is considering Chatwoot.
├─ Can Mohan commit ~30 focused hours/week for 8–10 weeks + 0.15 FTE ongoing?
│  ├─ Yes → Solo Mohan + Claude Code path. ~$19K cash / $64K all-in over 3 years.
│  └─ No → Chatwoot Enterprise Self-Hosted (~$182K). Still cheaper than Freshworks.
│
├─ Is a backup engineer available on standby for bus-factor mitigation?
│  ├─ Yes → Solo + Claude Code path approved.
│  └─ No → Pause. Either find a backup or fall back to Enterprise.
│
├─ Is legal comfortable with clean-room reimplementation using audited/rolify/omniauth-saml?
│  ├─ Yes → Solo + Claude Code path.
│  └─ No → Chatwoot Enterprise.
│
├─ Does Freshworks offer >40% discount on renewal?
│  ├─ Yes → Stay with Freshworks short-term, revisit in 12 months.
│  └─ No → Solo + Claude Code path recommended.
│
└─ Is customisation velocity the main driver?
   ├─ Yes → Solo + Claude Code (you get to own the codebase).
   └─ No → Chatwoot Enterprise (less surface area, less Mohan attention required).
```

## Recommended path

**Chatwoot Community Self-Hosted with a Mohan-built clean-room overlay using Claude Code**, subject to:

1. Legal counsel sign-off on the clean-room approach and `audited`/`rolify`/`omniauth-saml` gem usage.
2. the maintainer's bandwidth backfilled — ~30 focused hours/week for 8 weeks (with Weeks 9–10 buffer), dropping to ~0.15 FTE for ongoing maintenance.
3. Backup engineer identified on standby for bus-factor mitigation.
4. CX coordinator and cutover buddy named.
5. Week 0 scope frozen: 5 overlay features (SLA, audit, custom roles, capacity, SAML), plus time-based automation if Supervisor rules are load-bearing. No Captain AI. No companies. No voice.
6. Commitment to weekly upstream rebases + small bug-fix contributions to reduce drift.
7. A 6-month "if it's too painful, we buy Enterprise" escape hatch in the decision.

This is by a large margin the cheapest long-term path, keeps Self-Hosted Organization in control of feature direction, uses Chatwoot's strengths (MIT core + deep customisability), neutralises its weaknesses (paywalled enterprise features), and leverages Claude Code to compress a 4-person team's worth of work into a single focused operator.

## Cross-reference with the playbook

[[chatwoot-migration-playbook]] is the canonical week-by-week plan, fully aligned with the solo Mohan + Claude Code model. This document focuses on the *what to build* and *how much it costs*; the playbook focuses on the *when* and *with what rollback*.

## Related

- [[chatwoot-migration-from-freshworks]] — research hub
- [[chatwoot-migration-decision-memo]] — recommendation with scoring
- [[chatwoot-migration-playbook]] — 8-week cutover
- [[chatwoot-day1-export-map]] — Freshdesk/Freshchat export API inventory
- [[Chatwoot]]
- [[Self-Hosted Organization]]
