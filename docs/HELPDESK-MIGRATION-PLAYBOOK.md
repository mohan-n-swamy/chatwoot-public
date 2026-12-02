---
date: 2026-04-12
type: research
status: active
tags: [research, playbook, chatwoot, freshdesk, freshchat, NorthstarOps, whatsapp, migration, community-edition]
source: "[[chatwoot-migration-from-freshworks]]"
notebook_id: 8d1fb9e5-8ebe-45a7-a2af-f6c46ed8c37a
parent: "[[chatwoot-migration-from-freshworks]]"
---

# Chatwoot Migration — 8-Week Cutover Playbook (Solo Mohan + Claude Code)

Phased plan to move Self-Hosted Organization from Freshdesk + Freshchat to **Chatwoot Community Self-Hosted with a Mohan-built clean-room overlay** for the enterprise-only features (SLA, audit log, custom roles, agent capacity routing, SAML SSO). Zero WhatsApp number change, <1 hour customer-facing downtime. Build team is **Mohan + Claude Code (Opus 4.6) only** — no Rails lead, no Vue engineer, no SRE hire. Companions: [[chatwoot-migration-1pager]] (exec summary), [[chatwoot-migration-from-freshworks]] (hub), [[chatwoot-community-build-plan]] (what to build), [[chatwoot-migration-decision-memo]] (recommendation), [[chatwoot-day1-export-map]] (export API map).

**You are NOT paying Chatwoot for an enterprise license.** You ARE running Community Edition with a private overlay repo built by Mohan using Claude Code, adding the missing pieces with mature MIT gems plus clean-room Ruby/Vue.

## Ground rules

1. **Solo + AI build.** Mohan owns architecture, security review, and integration. Claude Code does the typing, generates tests, and assists with conflict resolution. Claude is a typist, not the engineer of record.
2. **Parallel tracks within a single Mohan.** Migration scripts (data), overlay build (features), and infra all run in parallel within the same week — Mohan rotates between them based on what's blocking. Tracks below are logical buckets, not separate people.
3. **Parallel run, not big-bang.** Freshworks stays fully live until Week 7. Chatwoot+overlay runs in shadow mode from Week 5.
4. **Rollback-first thinking.** Every phase has an explicit rollback trigger. Cutover weekend has a hard 4-hour rollback window.
5. **No scope creep.** Week 0 scope is frozen. Captain AI is OUT — `freshchat-bot v2` covers domain logic. Voice and Companies are OUT.
6. **Announce the maintenance window.** Customer-facing WhatsApp template message at T-48h and T-1h.
7. **Upstream-friendly.** Push bug fixes upstream weekly. Rebase against upstream main weekly. Keep the overlay thin so rebases stay cheap.
8. **Buffer is real.** Build is scoped at 8 weeks of focused work, but buffer Weeks 9–10 are part of the timeline. No compression.
9. **Burnout is a real risk.** Hard cap at ~50 hours/week for Mohan. Mandatory weekend break before cutover weekend. CX team owns agent training so Mohan does not run 30 training sessions personally.

## Team and roles

| Role | Owner | Weeks active | What they do |
|---|---|---|---|
| **Builder / Rails / Vue / SRE / Bot / Data migrator** | **Mohan** (~30 focused hours/week) | 0–8 + ongoing maintenance | Owns ALL engineering — overlay build, infra, data migration, bot rewrite, deploy, cutover. Rotates between tracks within each week. |
| **Pair-programmer / typist / test-generator / rebase-helper** | **Claude Code (Opus 4.6)** | 1–8 + ongoing | Generates code and tests on the maintainer's specs. Helps resolve upstream rebase conflicts. Drafts runbooks. Does not own architecture or security review. |
| **CX / ops coordinator** | Existing CX or ops team member (~0.25 FTE) | 5–8 | Owns 30-agent training, parallel-live coordination, agent feedback loop, sign-off. No engineering work expected. |
| **Cutover-weekend buddy** | One named ops or SRE peer | Week 7 only | Sits with Mohan during the Saturday cutover. Second set of eyes, can call rollback, can pick up the phone if Mohan is mid-task. No engineering. |
| **Compliance sponsor / legal** | Internal legal or compliance counsel | Weeks 0, 3, 7 | DPDP sign-off on overlay approach, audit-log coverage review, cutover go/no-go. |
| **Backup engineer (insurance)** | Internal eng peer or external contractor on retainer | On standby for Weeks 1–8 | Reads `OVERLAY.md` + ADRs cold and can take over within 5 days if Mohan is unavailable >5 days. Bus-factor mitigation only — does not contribute proactively. |

**Hard prerequisites before kickoff:**

- the maintainer's other responsibilities backfilled or paused for 8–10 weeks of ~30 focused hours/week.
- CX coordinator named.
- Cutover-weekend buddy named.
- Backup engineer identified (does not need to be hired full-time — can be on standby).
- Legal sign-off path agreed.

**If any prerequisite is missing, pause Week 0.** Do not start the build with bus factor of 1 and no backup plan.

## How a typical solo build day works

the maintainer's day-to-day during Weeks 1–6:

- **Morning block (3–4 hours):** Focused Claude Code session on one track. Load the spec for the day's task into a fresh Claude Code conversation, pair-program through the implementation. End with tests passing locally and a draft commit on `community-overlay`.
- **Midday (1–2 hours):** Manual review pass on the morning's code — read every line Claude generated, look for security holes, simplify, refactor, write the ADR snippet for `OVERLAY.md`. Merge.
- **Afternoon block (2–3 hours):** Switch tracks. Could be migration scripts, infra Terraform, bot rewrite, soak test results. Less Claude-Code-intensive — more manual verification, debugging, documentation.
- **End of day (15 min):** Tick the playbook checklist, push everything, write a one-line daily log to `daily/YYYY-MM-DD.md` in the vault.

This rhythm yields ~6 productive hours/day × 5 days = ~30 hours/week. At ~270 wall-clock hours of build work (per [[chatwoot-community-build-plan]]'s Claude Code estimate), the build fits in ~9 active weeks at this rate. Weeks 7 (cutover) and 8 (stabilisation) are higher intensity but lower on net new code.

## Week 0 — Pre-flight

**Goal:** green-light the project with all hard constraints validated.

- [ ] **Legal sign-off** on the clean-room overlay approach: Mohan writes new MIT-licensed code in `app/`, never copies code from `enterprise/`, uses `audited` / `rolify` / `omniauth-saml` / `business_time` gems. Legal reviews the approach against the Chatwoot Enterprise License terms.
- [ ] **Mohan bandwidth backfilled:** ~30 focused hours/week for 8 weeks (with Weeks 9–10 buffer) confirmed. Other Mohan responsibilities paused or delegated.
- [ ] **CX coordinator named** for Weeks 5–8 agent training + parallel-live coordination.
- [ ] **Cutover-weekend buddy named** for Week 7.
- [ ] **Backup engineer identified** (internal or external retainer) for bus-factor mitigation.
- [ ] **6-month escape hatch** written into the decision: if the overlay turns out harder than planned, fall back to Chatwoot Enterprise Self-Hosted at the next contract opportunity without restarting migration.
- [ ] Negotiated Freshworks end date locked in (typically 30–60 days notice; align with Week 8).
- [ ] AWS account + VPC + ap-south-1 capacity confirmed.
- [ ] **Meta Business Manager topology confirmed** — current Freshdesk WABA and any new Chatwoot WABA can live in the same Meta Business Manager / Portfolio. If not, consolidate BMs before Week 1.
- [ ] Display name on the WhatsApp business number is in "Approved" state (not Pending Review).
- [ ] **DPDP legal sign-off path** identified — confirm the `audited` gem-based audit log will be acceptable to legal.
- [ ] **Overlay repo structure agreed:** private fork of `chatwoot/chatwoot` at `NorthstarOps/chatwoot`. Branch strategy: `main` tracks upstream main; `community-overlay` is the deployed branch with all overlay commits cherry-picked or rebased on top.
- [ ] **Audit Freshdesk Supervisor rule count.** If >30 time-based rules are load-bearing, scope the time-based-automation sidecar into Week 3.
- [ ] Go/no-go meeting with exec sponsor.

**Rollback trigger:** any pre-flight check fails → delay kickoff. Do not start Week 1 if legal sign-off is pending, the maintainer's bandwidth is not backfilled, or no backup engineer is on standby.

## Week 1 — Infra stand-up + first data exports + overlay scaffolding

**Goal:** Chatwoot Community running on AWS at production spec, overlay repo scaffolded, full Freshworks data snapshotted.

**Tasks:**

- [ ] Provision AWS infra (use Terraform/CDK):
  - 2× EC2 c5.xlarge for Chatwoot web (ALB + auto-scaling group)
  - 1× EC2 c5.xlarge for Sidekiq workers
  - RDS PostgreSQL 16 db.t3.medium Multi-AZ with `pgvector` extension enabled
  - ElastiCache Redis 7 cache.t3.small
  - S3 bucket for attachments + CloudFront
  - AWS Secrets Manager for `.env` secrets including `ACTIVE_RECORD_ENCRYPTION` keys
  - Route 53 record for `chat.ops.example.orgternal`
- [ ] **Fork upstream `chatwoot/chatwoot`** to `NorthstarOps/chatwoot` (private). Delete `enterprise/` directory entirely from the deployed branch — Self-Hosted Organization is Community-only and will not run any enterprise code in production.
- [ ] **Scaffold the overlay repo structure:**
  - Branch `community-overlay` from `main` (which tracks upstream develop).
  - Add CI: rspec, eslint, vue test runner, security scan (`bundler-audit`, `brakeman`).
  - Add an `OVERLAY.md` documenting every Overlay-added file and feature, for future maintainers.
  - Set up GitHub Actions for weekly `git pull upstream develop` rebase rehearsal.
- [ ] Deploy Chatwoot Community v4.12+ via Docker Compose → migrate to helm on EKS post-soak if preferred.
- [ ] **Verify NO enterprise features active.** No `enterprise/` directory in the deployed image. No SLA model loaded. No audit log model loaded. Community-only baseline.
- [ ] **Add overlay gems** (in a clearly-marked Gemfile section): `audited`, `rolify`, `omniauth-saml`, `devise-saml-authenticatable`, `business_time`. Run `bundle install`. Commit Gemfile.lock to overlay branch.
- [ ] Configure observability: Sentry DSN, Datadog APM agent, `LOGRAGE_ENABLED=true`, CloudWatch log shipping.
- [ ] Smoke-test: create a throwaway inbox + WhatsApp Cloud API test number. Round-trip a message. Confirm webhook delivery to an echo service.
- [ ] **Freshworks exports (snapshot 1 of 3):**
  - `POST /api/v2/account/export` on Freshdesk → XML dump of tickets, conversations, KB, contacts.
  - `GET /api/v2/contacts`, `/companies`, `/agents`, `/groups`, `/ticket_fields`, `/canned_responses`, `/business_hours`, `/sla_policies`, `/scenario_automations`, `/automations/*/rules`, `/solutions/*` — dump each to JSON.
  - Freshchat `POST /reports/raw` with `Chat-Transcript` event → bulk message history dump.
  - Freshchat `GET /v2/users`, `/v2/agents`, `/v2/channels`, `/v2/groups` — to JSON.
  - Store everything in S3 bucket `NorthstarOps-freshworks-export-snapshot-1/`.

**Validation:**

- Chatwoot Community dashboard reachable at `chat.ops.example.orgternal`.
- Rails console: `Account.first.features` shows community feature set; **no SLA, no audit, no custom roles** (these come in Weeks 2–4 from the overlay).
- `audited` / `rolify` / `omniauth-saml` / `business_time` gems load without errors.
- Overlay branch CI green on baseline.
- Weekly upstream rebase dry-run completes with zero conflicts (baseline state).
- Freshworks exports archived with row counts matching Freshworks dashboard.

**Rollback trigger:** infra fails to handle 10K req/hr in a synthetic load test → upsize AWS instance types or re-architect before Week 2. Overlay gems conflict with Chatwoot's existing Gemfile → resolve in this week, do not defer.

## Week 2 — Data import scripts + audit log overlay + custom roles overlay

**Goal:** Static config replicated; first two overlay features (audit log, custom roles) built and merged to overlay branch. Mohan rotates between three tracks during the week — they are not parallel humans.

### Track A — Data migration (~10 hours, Mohan-driven, Claude Code generates scripts)

- [ ] **Manual rebuild in Chatwoot UI:**
  - Teams (map Freshdesk Groups + Freshchat Groups → Chatwoot Teams)
  - Inboxes (placeholder WhatsApp inbox; real one created Week 7)
  - Agents (manual user invite — role assignment deferred until custom roles ship)
  - Business hours per team (use Chatwoot's built-in business hours; the overlay extends them later for SLA pause logic)
  - Conversation statuses, priorities (Chatwoot defaults usually fit)
  - Labels (map from Freshdesk tags)
- [ ] **Scripted import (write small Python or Ruby scripts using Chatwoot Application API):**
  - Custom attribute definitions — map Freshdesk ticket fields + Freshchat custom properties → Chatwoot `custom_attribute_definitions` via `POST /api/v1/accounts/:id/custom_attribute_definitions`
  - Canned responses — from Freshdesk canned responses + Freshchat canned replies → `POST /api/v1/accounts/:id/canned_responses`
  - Macros — from Freshdesk scenario automations → `POST /api/v1/accounts/:id/macros` (content is often compatible; action mappings need massaging)
- [ ] **Automation rules (manual):**
  - Port Freshdesk Dispatchr (on-create) + Observer (on-update) rules → Chatwoot automation rules.
  - Catalog Freshdesk Supervisor (time-based) rules. Decide each: (a) reimplement via Chatwoot automation rule with `after_duration` if it fits, or (b) defer to Week 3 time-based automation sidecar in the overlay.
  - Agent-side "macros with side effects" (assignments, tag adds) → Chatwoot macros support these.
- [ ] Import contacts CSV: use Freshdesk `GET /api/v2/contacts` + Freshchat `GET /v2/users` → dedupe on phone number → upload CSV to Chatwoot `POST /api/v1/accounts/:id/contacts/import`.

### Track B — Overlay build: audit log (~15 wall-clock hours, Claude Code-assisted)

- [ ] Add `audited` gem migration: `rails generate audited:install && rails db:migrate`.
- [ ] In `app/models/`, add `audited` to: `Account`, `User`, `AccountUser`, `Inbox`, `InboxMember`, `Team`, `TeamMember`, `Macro`, `AutomationRule`, `AgentBot`, `Webhook`, `CannedResponse`, `CustomAttributeDefinition`. Configure `only:` and `except:` per model to control noise.
- [ ] Build `app/controllers/api/v1/accounts/audit_logs_controller.rb` that returns paginated audit records scoped to current account, filterable by user/date/auditable_type. Pundit-protect with admin-only policy.
- [ ] Add routes in `config/routes.rb` (overlay overlay file or careful merge with upstream — keep additions in a clearly-marked block to make rebases easier).
- [ ] Vue UI: `app/javascript/dashboard/routes/dashboard/settings/audit-log/Index.vue` — paginated table with filters.
- [ ] Sidebar nav: add "Audit Log" link visible only to admins.
- [ ] **Tests:** model spec for audited setup, controller spec for scoping, system spec for the UI.

### Track C — Overlay build: custom roles (~45 wall-clock hours, Claude Code-assisted)

- [ ] Add `rolify` gem migration: `rails generate rolify Role AccountUser --orm active_record && rails db:migrate`.
- [ ] Seed default roles: `agent`, `admin`, `billing_only`, `escalation_lead`, `auditor`. Map to Freshdesk roles as discovered in Week 0/1.
- [ ] **Audit every Pundit policy file** in `app/policies/` and update to consult role + permission map. This is the highest-risk sub-task — Mohan reads every modified file end-to-end before merge. Claude Code can suggest changes but cannot certify the absence of privilege escalation.
- [ ] Add `app/controllers/api/v1/accounts/custom_roles_controller.rb` for CRUD on roles. Admin-only.
- [ ] Vue UI: Settings → Roles page (`app/javascript/dashboard/routes/dashboard/settings/roles/`) with role-CRUD and per-user role assignment.
- [ ] **Security review:** Mohan does a personal pass on every modified policy file. Schedule a third-party pen-test for the role-escalation surface before cutover (Week 6 or pre-Week 7). Compare against the upstream Pundit baseline to ensure no regression.

**Validation:**

- Team structure diff-clean vs Freshdesk.
- Macros count matches; spot-check 10 random macros for side-effect parity.
- Contacts count matches Freshworks snapshot ±1%.
- Audit log captures every admin action on the listed models; spot-check 20 actions.
- Custom roles enforce expected access patterns: log in as each role, verify access scope.
- Mohan signs off on Pundit security review (mark in `OVERLAY.md`). Pen-test scheduled.
- All overlay commits merged to `community-overlay` branch.

**Rollback trigger:** the maintainer's Pundit policy review surfaces a privilege escalation → freeze, fix, re-review before proceeding to Week 3. Contacts import fails on phone-number normalisation >5% → reprocess source data.

## Week 3 — SLA engine overlay + SAML SSO overlay + KB import + time-based automation

**Goal:** Compliance-critical overlay features (SLA, SAML) shipped. Healthcare compliance posture validated.

### Track A — Overlay build: SLA engine (~70 wall-clock hours Claude-assisted; biggest single feature; start in parallel with Week 2 if Mohan has bandwidth)

- [ ] **Data model + migrations** (~150 LOC):
  - `SlaPolicy` — name, account_id, first_response_time_threshold (seconds), next_response_time_threshold, resolution_time_threshold, business_hours_id, applies_to_team_id, applies_to_inbox_id, priority_thresholds (jsonb)
  - `AppliedSla` — conversation_id, sla_policy_id, sla_status (active/hit/missed), first_response_due_at, resolution_due_at, first_response_met_at, resolution_met_at
  - `SlaEvent` — applied_sla_id, event_type (frt_due_soon/frt_breached/nrt_breached/resolution_breached), created_at, metadata
  - `OverlayBusinessHours` — extend or replace the Chatwoot business hours model with timezone-aware weekly schedule + holidays (use `business_time` gem helpers)
- [ ] **Service layer** (~150 LOC):
  - `Sla::EvaluateAppliedSlasJob` — Sidekiq cron every 5 min, walks active AppliedSla, computes elapsed time respecting business hours via `business_time`, updates status, fires webhooks + writes SlaEvent on breach
  - `Sla::AttachOnConversationCreatedListener` — listens for `conversation_created` event, finds matching SlaPolicy, creates AppliedSla
  - `Sla::PauseDuringNonBusinessHoursService` — handles pause logic
- [ ] **Controller + routes** (~80 LOC): admin REST endpoints for `SlaPolicy` CRUD and `AppliedSla` read; agent-facing `GET /conversations/:id/applied_sla` for the breach badge.
- [ ] **Vue UI** (~500 LOC):
  - Settings → SLA Policies page (CRUD, business-hours dropdown, priority thresholds)
  - Conversation card SLA badge (green/yellow/red based on time-to-breach)
  - Conversation header SLA banner with countdown timer
  - SLA report widget on the existing reports page
- [ ] Hook into `Conversation` model: `after_create :evaluate_sla_attachment`, `after_save :recompute_sla_due_times` (only if priority/team changed)
- [ ] Hook into `Message.create` for first-reply detection: when an outgoing agent message is created on a conversation with an active AppliedSla, mark `first_response_met_at`.
- [ ] **Tests:** model specs for time math edge cases (DST, holidays, multi-day pause), controller specs, system specs, full-day timezone simulation.

### Track B — Overlay build: SAML SSO (~20 wall-clock hours Claude-assisted)

- [ ] Add `omniauth-saml` to overlay Gemfile section. Add Devise SAML strategy.
- [ ] Add `app/models/saml_setting.rb` belonging to Account: sp_entity_id, idp_sso_target_url, idp_cert_fingerprint, attribute_statements (jsonb), name_identifier_format.
- [ ] Add OmniAuth callback route + controller.
- [ ] Add Vue Settings → SSO page for uploading IdP metadata XML or pasting fingerprint.
- [ ] Test with a real IdP — Self-Hosted Organization's Google Workspace SAML is the most likely target.

### Track C — KB + webhooks + bot agent setup (Mohan, Claude Code generates scripts)

- [ ] Knowledge base / solution articles: script a Freshdesk `GET /api/v2/solutions/categories` → `folders` → `articles` walker → Chatwoot Help Center `POST /api/v1/portals/:slug/articles`. Convert HTML to markdown via pandoc. Include metadata (tags, categories).
- [ ] Agent API access tokens: issue per-agent tokens for API use, store in secrets manager.
- [ ] Webhooks configured for downstream systems (internal analytics, audit log shipper, Slack notifications for SLA breach). HMAC-signed per `WebhookSecretable`.
- [ ] **Audit log validation pass:** confirm admin actions on agent, macro, automation rule, SLA policy are all logged via the overlay's `audited` integration. This is the DPDP compliance control. Walk through a 20-action checklist with the compliance sponsor.

### Track D — Time-based automation sidecar (~35 wall-clock hours Claude-assisted, only if Supervisor rule count from Week 0 audit is large)

- [ ] `ScheduledRule` model: name, conditions (jsonb), actions (jsonb), check_interval_minutes, enabled
- [ ] `ScheduledRules::EvaluateJob` — Sidekiq cron every 5 min, walks each enabled rule, evaluates conditions against `Conversation.where(...)`, applies actions
- [ ] Settings → Scheduled Rules CRUD UI
- [ ] Tests covering common Freshdesk Supervisor patterns: stale ticket reopen, escalation after N hours, auto-reassign

**Validation:**

- SLA policies created via API match what the UI shows.
- Time-math sanity test: a conversation created at 5pm Friday with a 2-hour FRT due during business hours (Mon–Fri 9am–6pm IST) breaches at 11am Monday (not 7pm Friday).
- DST/timezone edge case test passes.
- SAML login round-trips against Self-Hosted Organization's Google Workspace IdP (or whichever IdP is in use).
- KB round-trip: publish article in Chatwoot, read via API, render in agent help center.
- Webhook signature verification: downstream consumer can verify HMAC.
- Compliance sponsor signs off on audit log coverage.

**Rollback trigger:** SLA time math fails an edge case test → fix and re-test, do not advance until green. SAML round-trip fails → debug + fix; if IdP-side issue, work with Self-Hosted Organization IT before Week 4. Compliance sponsor refuses sign-off → engage legal, expand audit log coverage, iterate.

## Week 4 — Agent capacity routing overlay + WhatsApp BSP migration rehearsal + soak test

**Goal:** Last overlay feature (capacity routing) shipped. WhatsApp number move rehearsed end-to-end on a test number. Full soak test of Chatwoot+overlay at production load.

### Track A — Overlay build: agent capacity routing (~25 wall-clock hours Claude-assisted)

- [ ] Add `max_open_conversations` integer column to `InboxMember` (or create separate `CapacityPolicy` model if more flexibility needed).
- [ ] Build `AutoAssignment::CapacityAwareHandler` service in `app/services/auto_assignment/`. Query: agents in inbox where current open conversation count < their capacity, ordered by current load ASC.
- [ ] Add inbox config flag `assignment_strategy`: `round_robin` (default upstream), `capacity_aware` (overlay).
- [ ] Update Vue inbox settings page to show the dropdown + per-agent capacity input.
- [ ] Tests: simulate 100 conversations, 5 agents with varied capacity, assert assignment distribution matches expectation.

### Track B — WhatsApp BSP migration rehearsal (Mohan; manual click-through, not Claude-assisted)

- [ ] Acquire a secondary WhatsApp business number (or use a dev WABA).
- [ ] Connect secondary number to Freshdesk in a clean inbox.
- [ ] Dry-run the Meta Embedded Signup move from Freshdesk → Chatwoot for the secondary number:
  - Disable 2FA on the test number
  - Trigger Chatwoot's embedded signup flow
  - OTP verification
  - Measure the actual downtime window (stopwatch the gap between last Freshdesk message and first Chatwoot message)
- [ ] Confirm HSM templates sync from Meta to Chatwoot automatically after re-link.
- [ ] Re-test 2FA re-enable on the new WABA connection.
- [ ] Write the final runbook with exact click sequence + screenshots.
- [ ] Identify any gotchas (display-name mismatches, cool-down timers, pending review states).

### Track C — Production soak test (Mohan; mostly automated, run + monitor)

- [ ] Synthetic load test: 10K req/hr against the deployed Community+overlay stack for 24 hours. Measure Sidekiq queue latency, Postgres CPU, Redis memory, web response p95.
- [ ] SLA evaluation under load: 1000 concurrent active SLAs being evaluated by the cron job. Confirm no missed evaluations.
- [ ] Failover test: kill one EC2 web instance, confirm ALB routes around it.
- [ ] Backup restore test: take an RDS snapshot, restore to a parallel DB, confirm Chatwoot boots and reads data with the encryption keys from Secrets Manager.

**Validation:**

- Capacity routing distributes correctly under simulated load.
- Secondary WhatsApp number successfully moved end to end. Templates synced intact. Downtime window <15 min documented.
- 24-hour soak test passes with no Sidekiq stalls, no OOMs, no Postgres locks.
- Backup restore round-trip works.

**Rollback trigger:** WhatsApp downtime window >30 minutes or template sync fails → escalate to Meta + Chatwoot community channels. Delay Week 7 cutover by 1 week per escalation round. Soak test fails (Sidekiq stalls, OOMs, lock contention) → upsize infra and re-run before Week 5.

## Week 5 — Bot rewrite + shadow run + overlay regression testing

**Goal:** `freshchat-bot v2` runs against Chatwoot+overlay and handles real traffic in shadow mode. Overlay surfaces no regressions under production-shape traffic.

### Track A — Bot rewrite (Mohan, Claude Code refactors existing Python bot)

- [ ] **Bot rewire:** `freshchat-bot v2` consumes Chatwoot agent-bot webhook events:
  - `conversation_created` → bot greets, offers menu
  - `message_created` → bot parses intent, calls business logic
  - Bot actions write back via Chatwoot Application API (`POST /api/v1/accounts/:id/conversations/:id/messages`, `POST /conversations/:id/assignments`, etc.)
  - Preserve existing business logic for appointment booking, report status, escalation detection
  - Verify HMAC signature on incoming webhooks
- [ ] Deploy `freshchat-bot-v2` to AWS alongside Chatwoot in the same VPC.
- [ ] Connect bot to a test Chatwoot inbox (not the production WhatsApp inbox yet).
- [ ] **Shadow run:** mirror a sample of production WhatsApp traffic from Freshdesk webhook to both the current Freshchat bot AND the new Chatwoot bot (via a traffic-duplication Lambda). Compare responses for divergence. Target: 99% semantic match.
- [ ] Fix divergences. Iterate.

### Track B — Overlay regression testing (Mohan, Claude Code generates additional test cases as gaps surface)

- [ ] Run the full overlay test suite against the Week 4 deployed instance.
- [ ] **End-to-end SLA test under shadow traffic:** SLA timers tick correctly, breaches fire webhooks, breach badges appear in the agent UI.
- [ ] **End-to-end audit log test under shadow traffic:** every admin action on a sample of 50 actions appears in the audit log within 1 second.
- [ ] **End-to-end custom role test:** create test users with each role, attempt forbidden actions, assert all are denied.
- [ ] **End-to-end capacity routing test:** spike traffic on the test inbox to 5x capacity, assert overflow behaviour matches design (queue or fallback to round robin).
- [ ] **Upstream rebase rehearsal:** pull current upstream Chatwoot main, rebase the overlay branch, resolve any conflicts. Document the conflict surface.

**Validation:**

- `freshchat-bot v2` handles 1K shadow conversations with no critical errors.
- Divergence report shows <1% semantic difference from production bot.
- Overlay regression suite green on the deployed instance.
- Upstream rebase rehearsal completes with manageable conflicts (target: <30 min to resolve).

**Rollback trigger:** bot v2 divergence >5% or any P0 logic gap → roll back to Week 4, extend bot engineering, slip cutover by 1 week. Overlay regression suite reveals correctness bugs in SLA or audit log → fix in this week, do not defer.

## Week 6 — Agent training + parallel-live dry run

**Goal:** 30 agents comfortable with Chatwoot+overlay UI. End-to-end dry run with real users.

**Tasks:**

- [ ] Agent training sessions (2× 90 min group sessions, small groups of 6):
  - Chatwoot UI tour (Vue 3, command bar, keyboard shortcuts)
  - Inbox navigation, conversation lifecycle
  - Macros, canned responses, internal notes
  - Assigning, team transfers, priorities, status changes
  - **SLA indicators and breach warnings (overlay-built)**
  - **Custom role-based UI differences (overlay-built)**
- [ ] Hands-on practice inbox: each agent handles 20 practice conversations with scripted scenarios.
- [ ] **Parallel-live dry run:** route 5–10% of real WhatsApp traffic to the Chatwoot test inbox (via an intermediary BSP setup or a soft number). Run for 5 business days.
- [ ] Collect feedback from agents daily. Fix UI quirks (theme, keyboard shortcuts, custom dashboard).
- [ ] Pre-populate agent "quick actions" and team-specific dashboards.
- [ ] Sign-off checklist from support lead: all 30 agents pass a practice evaluation.
- [ ] **Overlay UI sign-off:** SLA badge, audit log viewer, custom roles all reviewed with agents and admins for usability.

**Validation:**

- Agent survey: ≥85% report confidence level ≥4/5.
- Parallel-live run shows no P0 bugs.
- SLA indicators (overlay) work on real data and update in <5 sec.
- CSAT survey hits Chatwoot and captures responses.
- No regressions on overlay features under live traffic shape.

**Rollback trigger:** any agent unable to complete basic tasks after training, OR parallel-live run surfaces a P0 bug in overlay or core → extend training + fix, slip cutover by 1 week.

## Week 7 — Cutover weekend

**Goal:** customer-facing WhatsApp number live on Chatwoot+overlay. Freshworks in read-only / legacy mode.

**Pre-cutover Friday:**

- [ ] T-48h: customer-facing WhatsApp broadcast template: "Our messaging system is getting an upgrade this weekend. You may experience brief delays on Sat evening IST."
- [ ] T-24h: final Freshworks export snapshot (snapshot 3 of 3). Capture delta contacts + any new tickets created in the last week. Upsert into Chatwoot.
- [ ] T-12h: final overlay smoke test on the production Chatwoot+overlay instance (SLA, audit log, custom roles, capacity routing, SAML login flow).
- [ ] T-6h: freeze Freshdesk automations, disable Freshchat IntelliAssign. Put all new messages into a single "migration holding" view manually worked by one agent.

**Cutover sequence (Saturday evening IST):**

1. T-0: announce in agent Slack. All agents pause.
2. Freshdesk: disconnect WhatsApp inbox (soft).
3. Freshdesk: disable 2FA on the WhatsApp business number.
4. Chatwoot: initiate Meta Embedded Signup flow for the real number.
5. OTP verification in Chatwoot (SMS/Voice fallback).
6. Confirm templates synced from Meta to Chatwoot.
7. Test message: send inbound from a test phone → verify it lands in Chatwoot.
8. Enable `freshchat-bot v2` on the production inbox.
9. Re-enable 2FA on the number via Chatwoot.
10. **Verify SLA timers start firing on the first real conversations.**
11. **Verify audit log captures the WABA reconnection event.**
12. Announce all-clear in agent Slack. Agents start handling live Chatwoot conversations.
13. Freshworks: leave inbox in read-only mode for historical reference (do NOT cancel yet).
14. Monitor Sidekiq queues, Sentry errors, WhatsApp delivery rates, **overlay-specific dashboards** (SLA evaluator job latency, audit log write rate) continuously for 12 hours.

**Rollback plan:**

- Trigger: any of (WhatsApp number not verified in Chatwoot within 2 hours, P0 bug in message delivery, SLA tracker broken, audit log not writing, custom role privilege bug).
- Action: re-link WABA back to Freshdesk via reverse embedded signup flow. Re-enable Freshchat bot. Notify customers of extended maintenance. Debrief + try again next weekend.
- **Rollback window is ~4 hours.** If you exceed that, you're committed forward — patch in place.

**Validation during cutover:**

- Inbound WhatsApp messages appear in Chatwoot within 5 seconds.
- Bot responses go out within 10 seconds.
- Agent assignment works (with capacity routing where configured).
- **Overlay SLA timers start on the first 5 conversations.**
- **Overlay audit log captures the WABA reconnection.**

## Week 8 — Stabilisation + decommission + upstream rebase rhythm

**Goal:** Chatwoot+overlay running smoothly. Freshworks contract wound down. Upstream rebase rhythm established.

**Tasks:**

- [ ] Monitor 7-day conversation metrics vs Freshworks baseline: volume, FRT, SLA adherence, CSAT.
- [ ] Tune Sidekiq worker concurrency based on observed load.
- [ ] Tune Postgres + Redis based on observed memory/CPU.
- [ ] Tune the SLA `EvaluateAppliedSlasJob` cron frequency if needed.
- [ ] Enable CloudFront CDN for WhatsApp media delivery (reduces S3 egress).
- [ ] Fix any agent-reported workflow paper-cuts.
- [ ] **Establish upstream rebase rhythm:** weekly `git pull upstream develop` + rebase `community-overlay`. Document the conflict-resolution playbook based on Week 5 + Week 8 experience.
- [ ] **First upstream contribution:** identify 1–2 small bug fixes or improvements made during the build that could benefit the wider community. Submit upstream PRs. This is a long-term burden-reduction strategy.
- [ ] **Decommission Freshworks:**
  - Final archive of all historical data (XML + S3)
  - Confirm with legal + finance that the archive is sufficient for DPDP retention
  - Cancel Freshworks subscription at the next renewal boundary
  - Revoke API keys, unlink integrations
- [ ] Post-mortem with the cutover team + exec sponsor.
- [ ] Internal engineering blog post on the migration + overlay approach.

**Validation at end of week 8:**

- 7-day SLA adherence ≥95% (match or beat Freshdesk baseline).
- Sentry error rate <0.1% of conversations.
- Agent satisfaction survey ≥4/5.
- DPDP audit-log spot check confirms coverage.
- Freshworks cancellation confirmed.
- Upstream rebase completed once during this week with <1 hour total resolution time.

## Ongoing maintenance after cutover

- **Daily:** Sidekiq + Sentry dashboard review (5 min). Watch overlay-specific metrics: SLA evaluator job latency, audit log write rate.
- **Weekly:** Postgres/Redis metrics, disk space, backup restore test rotation. **Upstream rebase** (`git pull upstream develop` + rebase `community-overlay`).
- **Monthly:** Chatwoot minor-version upgrade (staging first, prod on a maintenance window). Includes upstream + overlay test suites.
- **Quarterly:** major version upgrade rehearsal. Rotate `ACTIVE_RECORD_ENCRYPTION` keys per Chatwoot guidance. Review all open Pundit policies for drift.
- **Quarterly:** push pending overlay-derived bug fixes upstream.
- **On-call rotation:** Chatwoot joins existing SRE rotation. Alerts: Sidekiq queue latency >30s, Postgres CPU >80%, Redis memory >80%, WebSocket disconnect rate >1%, **SLA evaluator job missing schedule, audit log write failures**.

## Known risks and mitigations at-a-glance

| Risk | Severity | Mitigation |
|---|---|---|
| Overlay SLA engine timezone/business-hours bugs | High | Use `business_time` gem. Comprehensive test suite. DST + holiday + multi-day pause coverage. |
| Pundit policy gap allowing privilege escalation in custom roles | High | Mandatory security review by code reviewer. Pen-test the role escalation surface in Week 2. |
| `freshchat-bot v2` takes longer than 4 weeks | High | Start bot rewrite Week 2 in parallel. Don't wait for Week 5. |
| Meta BM topology block | High | Check in Week 0 pre-flight. Consolidate BMs before starting Week 1 if needed. |
| Audit log coverage insufficient for DPDP | High | Compliance sponsor sign-off in Week 3. Expand `audited` model coverage if gap. |
| Upstream rebase conflicts grow over time | Medium | Keep overlay thin, contribute upstream, rebase weekly not quarterly. |
| Supervisor-equivalent time-based automation | Medium | Build the sidecar in Week 3 if Supervisor rule count from Week 0 is large. |
| WABA migration downtime >30 min | Medium | Week 4 rehearsal. Delay by 1 week per rehearsal failure. |
| Agent resistance to new UI | Medium | Week 6 hands-on + feedback loops. Custom keyboard shortcuts if needed. |
| Sidekiq stalls under peak load | Medium | Pre-prod load test in Week 4. Scale horizontally. |
| pgvector missing during upgrade | Low | Week 1 infra includes extension from day 1. |
| **Bus factor of 1 — Mohan unavailable mid-build** | **High** | Daily commits, ADR per overlay feature in `OVERLAY.md`, Claude Code session transcripts retained. Backup engineer on standby. If Mohan out >5 days, project pauses cleanly at next phase boundary. |
| Mohan burnout from solo intensity | High | Hard cap at 50 hrs/week. Mandatory weekend break before cutover. CX team owns agent training. Buffer Weeks 9–10 absorb slip without compression. |
| Claude Code generates subtle bugs that pass tests | Medium-High | Every Claude PR gets a Mohan code-read pass. Adversarial test cases written by Mohan, not Claude. Pre-cutover Week 6 full audit of every overlay file. |
| Claude Code session productivity variance | Low-Medium | Mohan operates with focused specs per session, not exploratory prompting. Track session productivity weekly; adjust cadence if dropping. |

## Artifacts to maintain

- `/infra/chatwoot/` — Terraform/Helm configs
- `NorthstarOps/chatwoot` (private fork) with `community-overlay` branch
- `OVERLAY.md` — overlay file inventory + architecture decisions
- `/tools/freshworks-export/` — export scripts
- `/tools/chatwoot-import/` — import scripts
- `/runbooks/cutover-checklist.md` — printable cutover checklist
- `/runbooks/rollback-plan.md` — printable rollback steps
- `/runbooks/oncall-chatwoot.md` — on-call runbook including overlay-specific alerts
- `/runbooks/upstream-rebase-playbook.md` — weekly rebase procedure with known conflict patterns
- `/tools/scheduled-rules-sidecar/` — time-based automation overlay component (if built)

## Related

- [[chatwoot-migration-from-freshworks]] — research hub
- [[chatwoot-community-build-plan]] — overlay engineering plan with per-feature LOC + time estimates
- [[chatwoot-migration-decision-memo]] — recommendation + cost model
- [[chatwoot-day1-export-map]] — full export API inventory
- [[freshchat-bot]] — existing bot to be rewired
