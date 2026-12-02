> ⛔ FROZEN ARTIFACT — DO NOT EDIT (ruling 2026-06-11)
>
> `overlay/` is a frozen design artifact (ADRs + pre-integration snapshot of Apr-13). The ONLY Rails source of truth is the fork `mohan-n-swamy/chatwoot-overlay-fork` @ b757518. 7 files differ fork-side (sso_default_role rename, execution_errors rename, policy-context hash ×146, 19-policy retrofit) — back-port NOTHING. All future Rails work happens in the fork. CI guard: `.github/workflows/overlay-freeze.yml` fails any commit touching `overlay/app/`.

# OVERLAY.md -- Chatwoot Community Enterprise Overlay

Architecture Decision Records and file inventory for each overlay feature. One entry per feature, in build order.

---

## ADR-001: Audit Log

**Date:** 2026-04-12
**Status:** Implemented (backend). Frontend pending.
**Track:** A (audit-log)

### Context

Chatwoot Community Edition has no audit trail. Enterprise Edition provides one via `enterprise/app/models/enterprise/audit_log.rb`, but we cannot copy enterprise code. Self-Hosted Organization needs an audit trail for:

- Compliance: track who changed what, when, for internal audits
- Debugging: understand config drift (e.g., auto-assignment toggled off)
- Accountability: role changes, inbox reconfigurations, bot endpoint updates

### Decision

Use the `audited` gem (MIT, `collectiveidea/audited`, v5.7+) which provides:
- An `audits` table with before/after snapshots stored as JSONB
- A one-line `audited` class macro per model
- Automatic `current_user` detection via Devise/Warden integration
- `max_audits` config to cap per-record audit row count (set to 50)
- `request_uuid` grouping for bulk operations

**Clean-room approach:** No code copied from `enterprise/`. The `audited` gem is a standalone MIT dependency. The controller, policy, and query logic are original work.

### What we chose NOT to build

- **No custom `Overlay::AuditEvent` model.** The gem's `Audited::Audit` model is sufficient. Adding a wrapper model adds complexity with no benefit.
- **No CSV export.** Post-cutover scope. The API returns JSON; any export can be built later.
- **No Conversation/Message auditing.** Too high-churn (~100K conversations/month). Would flood the audits table. Config-level auditing only.
- **No `request_uuid` grouping UI.** Bulk operations (50 inbox member changes) create 50 rows, correctly grouped by `request_uuid`. A "grouped by request" view is v2 scope.

### Alternatives considered

1. **`paper_trail` gem** -- More popular but heavier. `audited` is simpler, sufficient for our needs, and the spec was already written for it.
2. **Custom event sourcing** -- Overkill for config auditing. Would require building serialization, storage, and query layers from scratch.
3. **Use Chatwoot Enterprise's audit log** -- Violates the clean-room constraint.

### Models audited (13 models, one line each)

| Model | Tracked fields | Association |
|-------|---------------|-------------|
| `Account` | name, locale, domain, support_email, auto_resolve_duration, limits | -- |
| `User` | name, email, type (excludes password/token fields) | -- |
| `AccountUser` | role, availability, auto_offline | associated_with: :account |
| `Inbox` | name, enable_auto_assignment, auto_assignment_config, greeting_*, working_hours_*, timezone, csat_survey_enabled | associated_with: :account |
| `InboxMember` | (all fields) | associated_with: :inbox |
| `Team` | name, description, allow_auto_assign | associated_with: :account |
| `TeamMember` | (all fields) | associated_with: :team |
| `Macro` | name, actions, visibility | associated_with: :account |
| `AutomationRule` | name, description, event_name, conditions, actions, active | associated_with: :account |
| `AgentBot` | name, description, outgoing_url | associated_with: :account |
| `Webhook` | url, subscriptions | associated_with: :account |
| `CannedResponse` | short_code, content | associated_with: :account |
| `CustomAttributeDefinition` | attribute_display_name, attribute_display_type, attribute_key, attribute_model | associated_with: :account |

### API

| Method | Path | Auth | Description |
|--------|------|------|-------------|
| GET | `/api/v1/accounts/:account_id/overlay/audit_logs` | Admin only | List with filters: auditable_type, user_id, action_type, since, until, page |
| GET | `/api/v1/accounts/:account_id/overlay/audit_logs/:id` | Admin only | Single audit record with full changes |

### Account scoping

Audits are scoped to the current account via two conditions (OR):
1. `auditable_type = 'Account' AND auditable_id = current_account.id`
2. `associated_type = 'Account' AND associated_id = current_account.id`

This ensures cross-account isolation without adding an explicit `account_id` column to the `audits` table (which would require forking the gem's migration).

### Security

- **Pundit policy:** `Overlay::AuditLogPolicy` -- only administrators can view.
- **Sensitive field exclusion:** User model explicitly excludes `encrypted_password`, `password_digest`, `tokens`, `sign_in_count`, `current_sign_in_at`, `last_sign_in_at`.
- **Read-only API:** No create/update/delete endpoints. Audit records are immutable.

### File inventory

**New files (overlay/):**
- `config/initializers/overlay_audited.rb` -- gem configuration
- `app/policies/overlay/audit_log_policy.rb` -- Pundit policy (admin-only)
- `app/controllers/api/v1/accounts/overlay/audit_logs_controller.rb` -- REST API
- `config/routes_overlay_audit_log.rb` -- route snippet to splice into fork
- `config/model_audit_lines.rb` -- reference: one-line macros per model
- `db/migrate/20260412000001_overlay_audit_install_audited.rb` -- audits table
- `spec/overlay/models/audit_integration_spec.rb` -- 14 model integration tests
- `spec/overlay/policies/audit_log_policy_spec.rb` -- 6 policy tests
- `spec/overlay/controllers/audit_logs_controller_spec.rb` -- 10 controller tests
- `OVERLAY.md` -- this file

**Files to modify in the Chatwoot fork (one line each):**
- 13 model files in `app/models/` (add `audited` macro)
- `config/routes.rb` (add overlay namespace block)
- `Gemfile` (add `gem 'audited', '~> 5.7'`)

### Test coverage

- **Model integration:** 14 tests covering create, update, destroy, field exclusion, association, and max_audits limit
- **Policy:** 6 tests covering admin permit, agent deny, and scope resolution
- **Controller:** 10 tests covering auth, account scoping, filtering (type, user, date, action), pagination, show, and cross-account isolation
- **Total:** 30 backend tests

---

## ADR-002: Custom Roles (RBAC)

**Date:** 2026-04-13
**Status:** Implemented (backend). Frontend pending.
**Track:** B (custom-roles)

### Context

Chatwoot Community Edition ships with two fixed roles: administrator and agent. Self-Hosted Organization needs finer-grained RBAC for:

- **Escalation leads:** manage conversations, contacts, teams, canned responses, macros -- but not account settings or billing
- **Billing-only users:** access reports and billing settings, read conversations/contacts, but no write access
- **Auditors:** read-only access to conversations, contacts, reports, and audit logs
- **Future:** SAML-mapped roles from IdP group assertions

Enterprise Edition has a custom roles feature, but clean-room constraint applies (docs/HLD.md D-004).

### Decision

Direct FK approach: `account_users.custom_role_id -> overlay_custom_roles.id`. No `rolify` gem -- simpler, fewer moving parts.

- **`Overlay::CustomRole` model** with a `permissions` string array (PostgreSQL array column)
- **31 granular permissions** covering: conversations (read/write/manage), contacts (read/write/manage), inboxes (read/manage), teams (read/manage), reports (read/manage), automation (read/manage), macros (read/manage), canned responses (read/manage), knowledge base (read/manage), agent bots (read/manage), webhooks, labels, campaigns, custom attributes, account settings, billing, audit log, SLA, and role management
- **`Overlay::RolePermissions` concern** mixed into `AccountUser` via initializer -- adds `has_permission?` and `has_any_permission?` methods
- **Permission resolution order:**
  1. `administrator?` (legacy role=1) -> ALL permissions, always. Short-circuit, no DB lookup.
  2. Agent (role=0) + `custom_role_id` set -> use `custom_role.permissions` array.
  3. Agent (role=0) + `custom_role_id` NULL -> default agent permissions (conversation_read, conversation_write, contact_read, contact_write, canned_response_read, macro_read, knowledge_base_read).
- **`Overlay::RoleManagementService`** for role assignment/revocation with account scoping
- **Full CRUD API** under `/api/v1/accounts/:account_id/overlay/custom_roles`
- **5 seed roles:** agent, admin, billing_only, escalation_lead, auditor

### What we chose NOT to build

- **No `rolify` gem.** The spec explicitly says no. Direct FK is simpler, avoids the polymorphic `roles`/`users_roles` tables, and keeps upstream rebases cheaper.
- **No modification to `ApplicationPolicy`.** The base policy class stays upstream-clean. Overlay policies use the `Overlay::BasePolicy` helper or inline `has_permission?` checks.
- **No frontend yet.** Vue components for the settings page (CustomRolesIndex, PermissionMatrix, UserRoleAssignment) are Phase 10 per spec. Backend is complete.
- **No Pundit policy retrofitting in this PR.** The spec lists 21 policy files to retrofit (Phase 3). That is a separate, high-risk PR requiring the maintainer's line-by-line review. The infrastructure (model, concern, service, controller, tests) is ready for it.

### Alternatives considered

1. **`rolify` gem** -- Polymorphic roles table with `resourcify`. More flexible but adds two join tables and a gem dependency for something achievable with a single FK + array column. Rejected per spec.
2. **Bitfield permissions** -- Compact but unreadable, hard to add new permissions, and PostgreSQL array operations are fast enough for our scale.
3. **Use Chatwoot Enterprise's custom roles** -- Violates the clean-room constraint.
4. **Simple enum extensions** -- Adding more enum values to `AccountUser.role` would require upstream migration changes and break on rebase.

### Security

- **Pundit policy:** `Overlay::CustomRolePolicy` -- only administrators or users with `role_manage` can CRUD roles
- **Administrator short-circuit:** `has_permission?` always checks `administrator?` first. The legacy admin path is never gated by custom roles.
- **Account scoping:** Controller queries always scope to `Current.account.overlay_custom_roles`, preventing cross-account role injection
- **Cross-account FK injection:** Test 5 in `privilege_escalation_spec.rb` documents that DB-level FK allows cross-account IDs, but controller scoping prevents it. Defense-in-depth.
- **Last admin protection:** Cannot downgrade the only administrator (tested in adversarial spec)
- **`SECURITY: Security maintainer must review` comment** on every policy file that will be modified in the retrofit phase
- **Pen-test scope:** All 21 policy files + CustomRolesController + agents update endpoint (when custom_role_id param is added)

### API

| Method | Path | Auth | Description |
|--------|------|------|-------------|
| GET | `/api/v1/accounts/:account_id/overlay/custom_roles` | Admin or role_manage | List all custom roles |
| GET | `/api/v1/accounts/:account_id/overlay/custom_roles/:id` | Admin or role_manage | Show single role |
| POST | `/api/v1/accounts/:account_id/overlay/custom_roles` | Admin or role_manage | Create a custom role |
| PATCH | `/api/v1/accounts/:account_id/overlay/custom_roles/:id` | Admin or role_manage | Update a custom role |
| DELETE | `/api/v1/accounts/:account_id/overlay/custom_roles/:id` | Admin or role_manage | Delete (nullifies users' custom_role_id) |

### Default seed roles

| Role | Permissions count | Key capabilities |
|------|------------------|-----------------|
| `agent` | 7 | Default agent: conversation read/write, contact read/write, canned response read, macro read, knowledge base read |
| `admin` | 31 | All permissions |
| `billing_only` | 4 | conversation read, contact read, report read, billing manage |
| `escalation_lead` | 15 | Full conversation/contact/team management, canned response/macro CRUD, reports, knowledge base |
| `auditor` | 4 | conversation read, contact read, report read, audit log read |

### File inventory

**New files (overlay/):**
- `app/models/overlay/custom_role.rb` -- model with 31-permission validation, seed role definitions
- `app/models/concerns/overlay/role_permissions.rb` -- `has_permission?` / `has_any_permission?` concern
- `app/services/overlay/role_management_service.rb` -- assign/revoke/list/user_permissions/seed
- `app/controllers/api/v1/accounts/overlay/custom_roles_controller.rb` -- REST CRUD
- `app/policies/overlay/custom_role_policy.rb` -- Pundit policy (admin or role_manage)
- `app/policies/overlay/base_policy.rb` -- shared base policy with `admin_or_permission?` helper
- `config/initializers/overlay_custom_roles.rb` -- patches AccountUser + Account at boot
- `config/routes/overlay_custom_roles.rb` -- route snippet reference
- `db/migrate/20260413000001_overlay_custom_roles_create_custom_roles.rb` -- creates `overlay_custom_roles` table
- `db/migrate/20260413000002_overlay_custom_roles_add_custom_role_to_account_users.rb` -- adds `custom_role_id` FK to `account_users` (idempotent)
- `db/seeds/overlay_custom_roles.rb` -- seed runner
- `lib/tasks/overlay_roles.rake` -- `rake overlay:seed_roles`

**Spec files (overlay/):**
- `spec/overlay/models/custom_role_spec.rb` -- 9 tests (validations, associations, constants)
- `spec/overlay/models/role_permissions_spec.rb` -- 9 tests (admin short-circuit, default agent, custom role, has_any)
- `spec/overlay/services/role_management_service_spec.rb` -- 8 tests (assign, revoke, list, permissions, seed)
- `spec/overlay/controllers/custom_roles_controller_spec.rb` -- 8 tests (CRUD, auth, scoping)
- `spec/overlay/policies/custom_role_policy_spec.rb` -- 10 tests (admin, role_manage, agent, auditor)
- `spec/overlay/policies/account_policy_spec.rb` -- 4 tests
- `spec/overlay/policies/agent_bot_policy_spec.rb` -- 6 tests
- `spec/overlay/policies/automation_rule_policy_spec.rb` -- 6 tests
- `spec/overlay/policies/campaign_policy_spec.rb` -- 4 tests
- `spec/overlay/policies/contact_policy_spec.rb` -- 8 tests (read/write/manage tiers)
- `spec/overlay/policies/conversation_policy_spec.rb` -- 5 tests
- `spec/overlay/policies/hook_policy_spec.rb` -- 3 tests
- `spec/overlay/policies/inbox_policy_spec.rb` -- 6 tests (read vs manage)
- `spec/overlay/policies/label_policy_spec.rb` -- 3 tests
- `spec/overlay/policies/macro_policy_spec.rb` -- 6 tests (read vs manage)
- `spec/overlay/policies/portal_policy_spec.rb` -- 5 tests
- `spec/overlay/policies/report_policy_spec.rb` -- 5 tests
- `spec/overlay/policies/team_policy_spec.rb` -- 6 tests
- `spec/overlay/policies/team_member_policy_spec.rb` -- 4 tests
- `spec/overlay/policies/user_policy_spec.rb` -- 4 tests
- `spec/overlay/policies/webhook_policy_spec.rb` -- 3 tests
- `spec/overlay/policies/article_policy_spec.rb` -- 4 tests
- `spec/overlay/policies/category_policy_spec.rb` -- 4 tests
- `spec/overlay/policies/assignment_policy_policy_spec.rb` -- 4 tests
- `spec/overlay/policies/csat_survey_response_policy_spec.rb` -- 4 tests
- `spec/overlay/security/privilege_escalation_spec.rb` -- 7 adversarial tests

**Files to modify in the Chatwoot fork (when integrating):**
- `app/models/account_user.rb` -- add `include Overlay::RolePermissions` + `belongs_to :custom_role`
- `app/models/account.rb` -- add `has_many :overlay_custom_roles`
- `config/routes.rb` -- add `namespace :overlay { resources :custom_roles }` inside accounts scope
- 21 policy files (Phase 3 retrofit, separate PR -- see spec for full list)
- Agents controller -- add `:custom_role_id` to permitted params

### Test coverage

- **Model:** 18 tests (custom_role validations + role_permissions concern)
- **Service:** 8 tests (assign, revoke, list, permissions, seed idempotency)
- **Controller:** 8 tests (CRUD lifecycle, auth, scoping)
- **Policies:** 10 custom_role_policy + 81 retrofit policy specs = 91 policy tests
- **Security:** 7 adversarial privilege escalation tests
- **Total:** 132 backend tests

**Correction (2026-06-11):** The 19-policy Pundit retrofit described in "No Pundit policy retrofitting in this PR" above was completed in the fork (`mohan-n-swamy/chatwoot-overlay-fork` @ b757518) and is NOT documented in this OVERLAY.md entry. The overlay/ snapshot predates the integration. Actual state: all 19 retrofit policy specs pass in the fork. Column name changes also landed in the fork: `default_role` → `sso_default_role`, `errors` → `execution_errors` (AR namespace clashes fixed 2026-04-13). The "Files to modify in the Chatwoot fork" table above is therefore partially superseded — those changes already exist in the fork. Do not re-apply them.

---

## ADR-003: SLA Engine

**Date:** 2026-04-14
**Status:** Implemented (backend). Frontend pending.
**Track:** C (sla-engine)

### Context

Chatwoot Community Edition has no SLA enforcement. Enterprise Edition provides one, but clean-room constraint applies (docs/HLD.md D-004). Self-Hosted Organization needs SLA tracking for:

- **First Response Time (FRT):** time from conversation creation to first agent reply
- **Next Response Time (NRT):** time from each incoming customer message to next agent reply
- **Resolution Time (RT):** time from conversation creation to resolution
- **Business hours awareness:** Self-Hosted Organization operates Mon-Fri 09:00-18:00 IST. SLA timers must pause outside business hours, on weekends, and on public holidays.
- **Pause/resume on snooze/pending:** SLA timers pause when conversation is snoozed or set to pending, resume when reopened.
- **Breach detection + webhooks:** cron job detects breaches every 5 minutes, emits events, fires webhooks for alerting.

### Decision

Custom SLA engine with five tables, six services, one Sidekiq cron job, one event listener, and a `BusinessTimeCalculator` that handles all time math respecting business hours, holidays, DST transitions, and pause states.

**Key design decisions:**

1. **All time math in `BusinessTimeCalculator`** -- single source of truth for business-hours calculations. No other service does its own time math.
2. **Thresholds stored as seconds** in the database. Simple, unambiguous, easy to compare.
3. **Per-policy business hours config** via `overlay_business_hours_configs` table. `nil` config = 24/7 (simple addition).
4. **Policy matching is AND logic** -- all scopes must match for a policy to apply. Highest priority wins.
5. **SLA attached at conversation creation only** -- no re-evaluation on reassignment or priority change (documented v1 limitation).
6. **Pause shifts deadlines forward** by the paused duration. Cumulative `paused_duration_seconds` tracks total paused time across multiple cycles.
7. **Breach detection is idempotent** -- the evaluate job can run multiple times without creating duplicate events.
8. **Breach webhooks** fire on every breach for external alerting integrations.

**Clean-room approach:** No code copied from `enterprise/app/models/sla_policy.rb` or `enterprise/app/services/sla/`. The `business_time` gem is available but we use our own `BusinessTimeCalculator` with per-policy configs (the gem's global config doesn't support per-policy business hours).

### What we chose NOT to build

- **No SLA re-evaluation on reassignment/priority change.** v1 limitation. SLA is attached at creation and stays.
- **No retroactive deadline recalculation** when business hours config changes. Only new conversations use updated config.
- **No SLA on resolved-then-reopened conversations.** SLA stays as hit/missed. v2 feature if needed.
- **No bot message exclusion from FRT.** Agent bot responses count as outgoing for FRT. Config flag is v2 scope.
- **No frontend yet.** Vue components (SlaPoliciesIndex, SlaStatusBadge, SlaCountdownTimer, etc.) are Phase 8 per spec.

### Alternatives considered

1. **`business_time` gem global config** -- Doesn't support per-policy business hours. We need different schedules for different SLA policies (e.g., premium vs standard support).
2. **Use Chatwoot Enterprise's SLA** -- Violates the clean-room constraint.
3. **Simple wall-clock timers (no business hours)** -- Insufficient. Self-Hosted Organization's 09:00-18:00 operation means a Friday 17:00 FRT with 2-hour threshold must resolve Monday 11:00, not Saturday 19:00.
4. **Real-time breach detection (no cron)** -- Would require a background thread or Redis-based scheduler. Cron every 5 minutes is simpler and sufficient for SLA breach granularity.

### Data model

| Table | Purpose | Key columns |
|-------|---------|-------------|
| `overlay_sla_policies` | SLA policy definition | name, frt/nrt/rt thresholds (seconds), priority, active, business_hours_config_id |
| `overlay_sla_policy_scopes` | Scope conditions (AND logic) | scope_type (inbox/team/priority/label), scope_value |
| `overlay_applied_slas` | SLA attached to a conversation | conversation_id (unique), due_at timestamps, met_at timestamps, paused_at, paused_duration_seconds |
| `overlay_sla_events` | Event log | event_type enum (frt_met/breached, nrt_met/breached, rt_met/breached, paused, resumed) |
| `overlay_business_hours_configs` | Timezone-aware weekly schedule + holidays | timezone (IANA), schedule (JSONB), holidays (date array) |

### Service architecture

| Service | Responsibility |
|---------|---------------|
| `BusinessTimeCalculator` | Add business seconds to a time. Calculate business seconds between two times. Handles weekends, holidays, DST. |
| `AttachService` | Match highest-priority SLA policy to conversation, create AppliedSla with calculated deadlines |
| `EvaluateAppliedSlasService` | Scan for breaches (FRT, NRT, RT). Idempotent. Fires webhooks. |
| `PauseResumeService` | Pause (set paused_at) / Resume (shift deadlines forward, accumulate duration) |
| `FirstReplyDetector` | Mark FRT met on first outgoing message. Clear NRT. |
| `NextResponseTrigger` | Set NRT deadline on incoming message |

### API

| Method | Path | Auth | Description |
|--------|------|------|-------------|
| GET | `/api/v1/accounts/:id/overlay/sla_policies` | Admin or sla_manage | List policies |
| GET | `/api/v1/accounts/:id/overlay/sla_policies/:id` | Admin or sla_manage | Show policy |
| POST | `/api/v1/accounts/:id/overlay/sla_policies` | Admin or sla_manage | Create policy |
| PATCH | `/api/v1/accounts/:id/overlay/sla_policies/:id` | Admin or sla_manage | Update policy |
| DELETE | `/api/v1/accounts/:id/overlay/sla_policies/:id` | Admin or sla_manage | Delete policy |
| GET | `/api/v1/accounts/:id/overlay/business_hours_configs` | Admin or sla_manage | List configs |
| POST | `/api/v1/accounts/:id/overlay/business_hours_configs` | Admin or sla_manage | Create config |
| PATCH | `/api/v1/accounts/:id/overlay/business_hours_configs/:id` | Admin or sla_manage | Update config |
| DELETE | `/api/v1/accounts/:id/overlay/business_hours_configs/:id` | Admin or sla_manage | Delete config |

### Security

- **Pundit policies:** `Overlay::SlaPolicyPolicy` and `Overlay::BusinessHoursConfigPolicy` -- admin or `sla_manage` permission for CRUD. `Overlay::AppliedSlaPolicy` -- any agent can view SLA status; admin or `report_read` for listing all.
- **Account scoping:** All controllers scope queries to `Current.account`.
- **Read-only applied SLAs:** No create/update/delete endpoints for applied SLAs. They are managed by services only.
- **`SECURITY: Security maintainer must review` comment** on all three policy files.

### File inventory

**New files (overlay/):**
- `app/models/overlay/sla_policy.rb`
- `app/models/overlay/sla_policy_scope.rb`
- `app/models/overlay/applied_sla.rb`
- `app/models/overlay/sla_event.rb`
- `app/models/overlay/business_hours_config.rb`
- `app/services/overlay/sla/business_time_calculator.rb`
- `app/services/overlay/sla/attach_service.rb`
- `app/services/overlay/sla/evaluate_applied_slas_service.rb`
- `app/services/overlay/sla/pause_resume_service.rb`
- `app/services/overlay/sla/first_reply_detector.rb`
- `app/services/overlay/sla/next_response_trigger.rb`
- `app/jobs/overlay/sla/evaluate_applied_slas_job.rb`
- `app/listeners/overlay/sla_listener.rb`
- `app/controllers/api/v1/accounts/overlay/sla_policies_controller.rb`
- `app/controllers/api/v1/accounts/overlay/business_hours_configs_controller.rb`
- `app/policies/overlay/sla_policy_policy.rb`
- `app/policies/overlay/applied_sla_policy.rb`
- `app/policies/overlay/business_hours_config_policy.rb`
- `config/routes/overlay_sla.rb`
- `db/migrate/20260414000001_overlay_sla_create_sla_policies.rb`
- `db/migrate/20260414000002_overlay_sla_create_sla_policy_scopes.rb`
- `db/migrate/20260414000003_overlay_sla_create_applied_slas.rb`
- `db/migrate/20260414000004_overlay_sla_create_sla_events.rb`
- `db/migrate/20260414000005_overlay_sla_create_business_hours_configs.rb`

**Spec files (overlay/):**
- `spec/overlay/models/sla_policy_spec.rb` -- 7 tests
- `spec/overlay/models/applied_sla_spec.rb` -- 5 tests + scopes
- `spec/overlay/models/business_hours_config_spec.rb` -- 5 tests + uniqueness
- `spec/overlay/services/sla/business_time_calculator_spec.rb` -- 13 tests (weekend spanning, DST spring/fall, holidays, midnight, before/after hours, multi-week, business_seconds_between)
- `spec/overlay/services/sla/evaluate_applied_slas_service_spec.rb` -- 6 tests
- `spec/overlay/services/sla/attach_service_spec.rb` -- 5 tests
- `spec/overlay/services/sla/pause_resume_service_spec.rb` -- 6 tests
- `spec/overlay/services/sla/first_reply_detector_spec.rb` -- 4 tests
- `spec/overlay/services/sla/next_response_trigger_spec.rb` -- 4 tests
- `spec/overlay/jobs/sla/evaluate_applied_slas_job_spec.rb` -- 2 tests
- `spec/overlay/listeners/sla_listener_spec.rb` -- 7 tests
- `spec/overlay/controllers/sla_policies_controller_spec.rb` -- 7 tests

**Files to modify in the Chatwoot fork (when integrating):**
- `app/models/conversation.rb` -- add `has_one :overlay_applied_sla, class_name: 'Overlay::AppliedSla', dependent: :destroy`
- `app/models/account.rb` -- add `has_many :overlay_sla_policies` + `has_many :overlay_business_hours_configs`
- `config/routes.rb` -- add overlay SLA routes block
- `config/schedule.yml` -- add cron entry for `Overlay::Sla::EvaluateAppliedSlasJob`
- `Gemfile` -- add `business_time`, `sidekiq-cron` if not present
- Chatwoot event subscriber config -- register `Overlay::SlaListener`

### Test coverage

- **Models:** 17 tests (sla_policy validations + matching, applied_sla breach/pause/time, business_hours_config schedule/timezone)
- **Services:** 25 tests (business_time_calculator 13, evaluate 6, attach 5, pause_resume 6, first_reply 4, next_response 4)
- **Job:** 2 tests (delegation + queue)
- **Listener:** 7 tests (conversation_created, status changes, message handling)
- **Controller:** 7 tests (CRUD, auth, scoping, validation)
- **Total:** 58 backend tests

---

## ADR-004: SAML SSO

**Date:** 2026-04-13
**Status:** Implemented (backend + frontend). Blocked on the maintainer's manual Google Workspace SAML test.
**Track:** D (saml-sso)

### Context

Chatwoot Community Edition has no SSO. Enterprise Edition provides SAML via proprietary code in `enterprise/`. Self-Hosted Organization needs SAML SSO to allow agents to log in via Google Workspace, eliminating password management for 30 agents.

### Decision

Use `omniauth-saml` (MIT) and `devise-saml-authenticatable` (MIT) gems, already added to the fork's Gemfile on the `community-overlay` branch. Dynamic per-account SAML configuration via a setup lambda in a separate Devise initializer (does NOT modify upstream's `devise.rb`).

**Key design choices:**

- **Per-account SAML settings** stored in `overlay_saml_settings` table. One setting per account (uniqueness constraint). Allows multi-tenant SSO if needed.
- **`idp_cert` encrypted at rest** via Rails 7 `encrypts`. Never exposed in API responses — only `idp_cert_present: true/false`.
- **Dynamic OmniAuth configuration** via `Overlay::SamlSettingsResolver` — reads account from `account_id` param or RelayState JSON, loads that account's SAML config, and merges into the OmniAuth strategy options.
- **Auto-provision toggle** — when enabled, creates new Chatwoot users on first SAML login with `confirmed_at` pre-set (no email verification needed for IdP-authenticated users). Safe for Self-Hosted Organization because only valid Google Workspace identities can trigger this.
- **Email normalization** — all SAML-provided emails normalized to lowercase before `User.find_by`. Prevents duplicate accounts from case differences.
- **RelayState fallback** — some IdPs strip RelayState. Falls back to `session[:saml_account_id]` set during SAML initiation.
- **Metadata parser** — `Overlay::SamlMetadataParser` wraps `OneLogin::RubySaml::IdpMetadataParser` so admins can upload IdP metadata XML instead of manually entering fields.
- **Custom role integration** — `SamlUserBuilder` checks for `Overlay::CustomRole` (from ADR-002) and maps SAML role attributes to custom roles if the overlay is loaded.
- **Separate initializer** — `overlay_saml.rb` does NOT touch upstream's `config/initializers/devise.rb`. Adds a second `Devise.setup` block with the SAML strategy.
- **Password login preserved** as fallback (break-glass if IdP is down).

### What we chose NOT to build

- **No IdP-initiated login** — only SP-initiated (user clicks "Sign in with SSO" on Chatwoot login page). Simpler, more secure.
- **No SCIM provisioning** — users are provisioned on first SAML login. SCIM (automated user lifecycle sync) is v2 scope.
- **No multi-IdP per account** — one SAML config per account. Sufficient for Self-Hosted Organization's single Google Workspace domain.
- **No SAML Single Logout (SLO)** — the `idp_slo_target_url` field is stored but not actively used. SLO is fragile and rarely needed; password login remains as fallback.

### Alternatives considered

1. **OIDC (OpenID Connect)** — Google Workspace supports OIDC, but Chatwoot's existing Devise/OmniAuth stack is better suited to SAML. OIDC could be added later as a second provider.
2. **Use Chatwoot Enterprise's SAML** — violates clean-room constraint.
3. **External SSO proxy (e.g., Keycloak)** — adds infrastructure complexity. Direct SAML integration is simpler for a single IdP.

### Security

- **Certificate validation:** SAML response signatures are always validated by `omniauth-saml`. Never skipped.
- **`idp_cert` encrypted at rest** via Rails 7 `encrypts` (uses `ACTIVE_RECORD_ENCRYPTION` keys from `.env`).
- **`idp_cert` never in API responses.** The `setting_response` helper explicitly excludes it and returns `idp_cert_present` boolean only.
- **Auto-provision risk:** controlled by toggle. Only people with valid IdP identities can create accounts. Safe for single-tenant Google Workspace.
- **CSRF on callback:** SAML callback POST comes from IdP (cross-origin). OmniAuth handles CSRF exemption automatically.
- **Pundit policy:** `Overlay::SamlSettingPolicy` — admin-only, or users with `account_manage` permission (from ADR-002 custom roles).
- **Password login remains available** as fallback if IdP is down.
- **Pen-test scope:** SamlSettingsController (CRUD), SamlCallbacksController (callback), SamlSessionsController (initiation), SamlSettingPolicy.

### API

| Method | Path | Auth | Description |
|--------|------|------|-------------|
| GET | `/api/v1/accounts/:id/overlay/saml_settings` | Admin | Show SAML config (cert redacted) |
| POST | `/api/v1/accounts/:id/overlay/saml_settings` | Admin | Create SAML config |
| PUT | `/api/v1/accounts/:id/overlay/saml_settings` | Admin | Update SAML config |
| DELETE | `/api/v1/accounts/:id/overlay/saml_settings` | Admin | Remove SAML config |
| POST | `/api/v1/accounts/:id/overlay/saml_settings/upload_metadata` | Admin | Parse IdP metadata XML |
| GET | `/api/v1/accounts/:id/overlay/saml_settings/sp_metadata` | Admin | Download SP metadata XML |
| GET | `/auth/overlay_saml?account_id=X` | Public | Initiate SAML login |
| POST | `/auth/saml/callback` | OmniAuth | SAML assertion callback |
| GET | `/auth/saml/callback` | OmniAuth | SAML callback (GET variant) |

### File inventory

**New files (overlay/):**

*Backend:*
- `app/models/overlay/saml_setting.rb` — per-account SAML config model with `encrypts :idp_cert`
- `app/services/overlay/saml_settings_resolver.rb` — dynamic OmniAuth config per account
- `app/services/overlay/saml_user_builder.rb` — find/create user from SAML response
- `app/services/overlay/saml_metadata_parser.rb` — parse IdP metadata XML
- `app/controllers/overlay/saml_callbacks_controller.rb` — OmniAuth SAML callback
- `app/controllers/overlay/saml_sessions_controller.rb` — SAML login initiation
- `app/controllers/api/v1/accounts/overlay/saml_settings_controller.rb` — admin CRUD API
- `app/policies/overlay/saml_setting_policy.rb` — Pundit policy (admin-only)
- `config/initializers/overlay_saml.rb` — Devise SAML strategy + Account association
- `config/routes/overlay_saml.rb` — route reference documentation
- `db/migrate/20260413100001_overlay_sso_create_saml_settings.rb` — creates table

*Frontend:*
- `app/javascript/dashboard/components-next/overlay/sso/SamlSettingsPage.vue` — main settings page
- `app/javascript/dashboard/components-next/overlay/sso/SamlConfigForm.vue` — manual config form
- `app/javascript/dashboard/components-next/overlay/sso/SamlMetadataUpload.vue` — drag-and-drop XML upload
- `app/javascript/dashboard/components-next/overlay/sso/SamlTestButton.vue` — test SSO button
- `app/javascript/dashboard/components-next/overlay/sso/SamlSpMetadataDownload.vue` — download SP metadata
- `app/javascript/dashboard/components-next/overlay/sso/SamlAttributeMapping.vue` — key-value attribute editor
- `app/javascript/dashboard/components-next/overlay/sso/SsoLoginButton.vue` — login page SSO button
- `app/javascript/dashboard/components-next/overlay/sso/useSamlSettings.js` — composable for CRUD
- `app/javascript/dashboard/store-next/overlay/samlSettings.js` — Pinia store
- `app/javascript/dashboard/routes/dashboard/settings/overlay/sso.routes.js` — route registration

*Specs:*
- `spec/overlay/models/saml_setting_spec.rb` — 12 tests (validations, encryption, associations, defaults)
- `spec/overlay/services/saml_user_builder_spec.rb` — 15 tests (existing user, new user, provision error, role mapping, email normalization)
- `spec/overlay/services/saml_metadata_parser_spec.rb` — 5 tests (parse, fields, SLO, invalid XML)
- `spec/overlay/controllers/saml_settings_controller_spec.rb` — 8 tests (CRUD, auth, cert redaction, metadata)
- `spec/overlay/controllers/saml_callbacks_controller_spec.rb` — 5 tests (valid callback, provision error, invalid response, disabled account, GET variant)
- `spec/overlay/policies/saml_setting_policy_spec.rb` — 18 tests (admin permit, agent deny, custom role with account_manage)

**Files to modify in the Chatwoot fork (when integrating):**
- `app/models/user.rb` — add `devise :omniauthable, omniauth_providers: [:saml]`
- `config/routes.rb` — add SAML callback routes + settings API namespace
- `Gemfile` — add `gem 'omniauth-saml'` and `gem 'devise-saml-authenticatable'` (already done on community-overlay branch)

### Test coverage

- **Model:** 12 tests (validations, encryption at rest, uniqueness, saml_options, defaults)
- **Services:** 20 tests (SamlUserBuilder: 15, SamlMetadataParser: 5)
- **Controllers:** 13 tests (SamlSettingsController: 8, SamlCallbacksController: 5)
- **Policies:** 18 tests (admin/agent/custom role for all 6 actions)
- **Total:** 63 backend tests
- **Frontend:** 4 Vitest specs (SamlSettingsPage, SamlConfigForm, SamlMetadataUpload, SamlAttributeMapping)

### Blocked

Manual Google Workspace SAML testing (8 items in the spec) must be completed by Mohan before this feature is marked as Done.

---

## ADR-005: Capacity-Aware Agent Routing

**Date:** 2026-04-15
**Status:** Implemented (backend). Frontend pending.
**Track:** E (capacity-routing)

### Context

Chatwoot Community Edition's auto-assignment is round-robin only -- it cycles through agents regardless of workload. Self-Hosted Organization handles ~100K WhatsApp conversations/month with 30 agents. Round-robin causes:

- **Overloaded agents** who are already handling complex conversations get new ones piled on
- **Uneven distribution** when agents have different capacity (e.g., senior agents handling escalations vs junior agents on simple queries)
- **No visibility** into agent workload for supervisors

Enterprise Edition has no capacity-aware routing either. This is a greenfield overlay feature.

### Decision

Pure Ruby capacity-aware assignment strategy layered on top of existing auto-assignment infrastructure. No new gems -- uses existing `auto_assignment_config` JSONB column on Inbox and adds one integer column to `inbox_members`.

**Key design decisions:**

1. **Per-inbox-member capacity** via `max_open_conversations` column on `inbox_members`. Each agent can have a different limit per inbox.
2. **Account-level default** via `default_agent_capacity` column on `accounts`. Falls back when per-member value is nil.
3. **Nil = unlimited.** When both per-member and account default are nil, the agent has no capacity limit. Intentional -- opt-in enforcement.
4. **Strategy stored in existing JSONB.** `auto_assignment_config['assignment_strategy']` = `'capacity_aware'` or `'round_robin'` (default). No new columns on `inboxes`.
5. **Least-loaded-first algorithm.** Among online agents below capacity, pick the one with the fewest open+pending conversations. Deterministic tie-break by InboxMember id (earliest added wins).
6. **Prepend, not replace.** `Overlay::CapacityAutoAssignment` is prepended to `Conversation`, so `super` calls the original `auto_assign_agent` for round-robin inboxes or as fallback.
7. **Configurable fallback.** `auto_assignment_config['fallback_to_round_robin']` = true means if all agents are at capacity, fall through to original round-robin. If false/absent, conversation stays unassigned.
8. **Point-in-time snapshot.** `current_open_count` is a live query, not a cached counter. Race conditions under high concurrency can push 1-2 conversations over capacity. Acceptable in v1.
9. **Zero capacity = escalation-only.** `max_open_conversations: 0` means the agent is never auto-assigned but can still receive manual assignments.

### What we chose NOT to build

- **No Redis-based real-time counter.** Live DB count is sufficient for our scale (~30 agents). Counter caches add complexity and staleness risk.
- **No weighted routing.** We don't weight by conversation complexity/priority. Least-loaded is the right heuristic for v1.
- **No agent skill matching.** All inbox members are treated as interchangeable within an inbox. Skill-based routing is a separate feature if needed.
- **No queue/waiting room.** When all agents are at capacity with no fallback, the conversation is simply unassigned. A visible queue UI is v2 scope.
- **No frontend yet.** Vue components (InboxAssignmentStrategy dropdown, AgentCapacityTable, CapacityIndicator badge) are Phase 9 per spec. Backend is complete.

### Alternatives considered

1. **Redis counter cache for open conversation counts** -- Faster reads but introduces cache invalidation complexity. At 30 agents, the live DB count (indexed query) takes <1ms.
2. **Sidekiq background job for assignment** -- Adds latency to assignment. Synchronous assignment in the request cycle is fine for our load.
3. **New `assignment_strategies` table** -- Over-engineered. The JSONB column already exists and is the right place for a strategy flag.
4. **Modify upstream `AutoAssignmentHandler` directly** -- Would make upstream rebases painful. Prepending a concern keeps the overlay isolated.

### Algorithm

```
1. Is inbox.assignment_strategy == 'capacity_aware'?
   NO  -> call super (original round-robin)
   YES -> continue

2. Get all inbox_members for this inbox
3. Filter to online/busy agents (via OnlineStatusTracker)
4. Filter to agents where current_open_count < max_capacity
5. Sort remaining by [current_open_count ASC, inbox_member.id ASC]
6. Assign conversation to the first agent in sorted list

7. If no agents remain (all at capacity):
   - fallback_to_round_robin == true? -> call super
   - else -> leave conversation unassigned
```

### Edge cases handled

| Case | Behavior |
|------|----------|
| Race condition (two simultaneous assignments) | Both may land on same agent, pushing 1-2 over capacity. Acceptable in v1. |
| Agent goes offline after assignment | Conversation stays assigned. Correct behavior. |
| Zero capacity (`max_open_conversations: 0`) | Agent never auto-assigned. Can still be manually assigned. |
| Null capacity in capacity_aware mode | Treated as unlimited. Agent absorbs overflow. |
| Conversation transferred between inboxes | New inbox's strategy applies on next assignment. |
| Agent has only resolved/snoozed conversations | Those don't count toward load. Agent is available. |

### API

| Method | Path | Auth | Description |
|--------|------|------|-------------|
| GET | `/api/v1/accounts/:account_id/overlay/inboxes/:inbox_id/capacity` | Admin or inbox_manage | Capacity report for all agents in inbox |
| PATCH | `/api/v1/accounts/:account_id/overlay/inboxes/:inbox_id/capacity` | Admin or inbox_manage | Update per-agent max_open_conversations |
| GET | `/api/v1/accounts/:account_id/overlay/capacity_settings` | Admin or inbox_manage | Account-level default capacity |
| PUT | `/api/v1/accounts/:account_id/overlay/capacity_settings` | Admin or inbox_manage | Update account default_agent_capacity |

### Security

- **Pundit policy:** `Overlay::CapacitySettingPolicy` -- delegates to `InboxPolicy#update?` semantics. Admin or users with `inbox_manage` permission.
- **Account scoping:** Controller scopes inbox lookup to `Current.account.inboxes`. No cross-account access.
- **Input validation:** `max_open_conversations` must be non-negative integer or null. Negatives rejected with 422.
- **Capacity report is admin-only data.** Shows agent load counts which are operational metrics, not agent-visible.
- **SECURITY: Security maintainer must review** the policy file before integration.

### Data model changes

| Table | Column | Type | Default | Notes |
|-------|--------|------|---------|-------|
| `inbox_members` | `max_open_conversations` | integer | nil | Per-agent per-inbox capacity limit |
| `accounts` | `default_agent_capacity` | integer | nil | Account-wide fallback capacity |

No new tables. Two columns added to existing tables.

### File inventory

**New files (overlay/):**

*Migrations:*
- `db/migrate/20260415000001_overlay_capacity_add_max_open_to_inbox_members.rb` -- adds column to inbox_members
- `db/migrate/20260415000002_overlay_capacity_add_default_capacity_to_accounts.rb` -- adds column to accounts

*Model concerns:*
- `app/models/concerns/overlay/inbox_member_capacity.rb` -- max_capacity, at_capacity?, current_open_count, available_capacity
- `app/models/concerns/overlay/inbox_capacity_config.rb` -- assignment_strategy, capacity_aware_assignment?
- `app/models/concerns/overlay/capacity_auto_assignment.rb` -- prepended to Conversation, overrides auto_assign_agent

*Service:*
- `app/services/overlay/auto_assignment/capacity_aware_handler.rb` -- core routing: find_available_agent, capacity_report

*Controller:*
- `app/controllers/api/v1/accounts/overlay/capacity_controller.rb` -- REST API for capacity management

*Policy:*
- `app/policies/overlay/capacity_setting_policy.rb` -- Pundit policy (admin or inbox_manage)

*Config:*
- `config/initializers/overlay_capacity_routing.rb` -- patches InboxMember, Inbox, Conversation at boot
- `config/routes/overlay_capacity.rb` -- route reference documentation

*Specs:*
- `spec/overlay/models/concerns/inbox_member_capacity_spec.rb` -- 9 tests (capacity math, boundaries, unlimited)
- `spec/overlay/models/concerns/inbox_capacity_config_spec.rb` -- 7 tests (strategy resolution, defaults)
- `spec/overlay/services/auto_assignment/capacity_aware_handler_spec.rb` -- 9 tests (routing, offline, tie-break, report)
- `spec/overlay/services/auto_assignment/capacity_load_test_spec.rb` -- 4 tests (45-conversation fill, 46th nil, resume after resolve, even spread)
- `spec/overlay/integration/capacity_auto_assignment_spec.rb` -- 4 tests (end-to-end: capacity assign, round-robin passthrough, fallback, unassigned)
- `spec/overlay/controllers/capacity_controller_spec.rb` -- 6 tests (admin CRUD, agent 403, scoping, validation)

**Files to modify in the Chatwoot fork (when integrating):**
- `config/routes.rb` -- add overlay capacity routes inside accounts scope
- No model files need manual modification -- the initializer handles `include`/`prepend` at boot

### Test coverage

- **Model concerns:** 16 tests (InboxMemberCapacity: 9, InboxCapacityConfig: 7)
- **Service:** 13 tests (CapacityAwareHandler: 9, load simulation: 4)
- **Integration:** 4 tests (end-to-end assignment scenarios)
- **Controller:** 6 tests (auth, CRUD, validation, scoping)
- **Total:** 39 backend tests

**Correction (2026-06-11):** The "Race condition — acceptable in v1" claim in the Edge cases table above is falsified by the revival audit (2026-06-11, §4 H2). The audit found that the capacity read-then-write race is not a rare corner case — it is *routine at peak load* (~28 req/s at 10× avg-hour on the shared 4CPU/8GB VPS). "Acceptable in v1" is no longer a valid posture for a 100K-conversation/month production system. Fix required before production: single grouped COUNT query + memoize + partial index `(inbox_id, assignee_id) WHERE status IN (0,2)` + advisory lock (FP-2 fix-pack item 2 in `12-revival-spec.md`). Additionally, upstream v4.14.2 rearchitected auto-assignment to Redis token-coalesced `enqueue_for_inbox` — the capacity routing prepend must be re-verified against this new gate post-rebase.

---

## ADR-006: Scheduled Rules (Time-Based Automation)

**Date:** 2026-04-15
**Status:** Implemented (backend). Frontend pending.
**Track:** F (scheduled-rules)

### Context

Chatwoot Community Edition has only event-based automation (`AutomationRule` fires on `conversation_created`, `message_created`, etc.). There is no time-based automation. Freshdesk's "Supervisor" rules scan conversations periodically and apply actions based on time-based conditions (e.g., "if open for 48h with no response, escalate"). Self-Hosted Organization uses ~30 active Supervisor rules in Freshdesk; without a replacement, these workflows would be lost in the migration.

### Decision

Build a separate `Overlay::ScheduledRule` model for time-based evaluation, using `sidekiq-cron` (already added for the SLA engine, ADR-003) to run a lightweight sweep job every 5 minutes. The sweep checks which rules are due based on their `check_interval_minutes`, evaluates JSONB conditions against conversations via ActiveRecord queries, and applies JSONB-defined actions.

**Key design choices:**

1. **Interval-based, not cron-expression-based.** Rules specify `check_interval_minutes` (5--1440) rather than cron expressions. Simpler for non-technical users to configure, and the 5-minute Sidekiq sweep granularity means sub-minute precision is unnecessary.
2. **All conditions are AND logic.** A conversation must match every condition in the array to be acted on. OR logic is v2 scope.
3. **Conditions and actions stored as JSONB arrays.** Same pattern as Chatwoot's existing `AutomationRule.conditions` and `AutomationRule.actions`, keeping mental model consistent for operators familiar with the codebase.
4. **Separate execution log table** (`overlay_scheduled_rule_executions`) records every run: matched count, acted count, errors, timing. Critical for debugging rules that match too broadly or fail silently.
5. **Safety limit: 500 conversations per rule per run.** Prevents a misconfigured rule from locking up Sidekiq for minutes. Overflow is logged and picked up on the next run.
6. **`execute_now` admin-only endpoint.** Allows manual triggering for testing, but restricted to full administrators (not `automation_manage`) due to blast radius.

**Clean-room approach:** No code from enterprise/. The condition evaluator and action applicator are original work. Condition evaluation uses parameterized ActiveRecord queries exclusively.

### What we chose NOT to build

- **No cron expression field.** Interval-based scheduling is simpler and sufficient. A "run at 09:00 daily" use case is handled by `check_interval_minutes: 1440`.
- **No OR logic in conditions.** All conditions are AND. OR logic would require nested condition groups and a recursive evaluator -- overkill for v1.
- **No retry on webhook failure.** Failed webhooks are logged in the execution record. No automatic retry in the same run. Idempotent re-evaluation on next sweep is sufficient.
- **No execution log cleanup job (yet).** The spec calls for purging logs after 30 days. This is a separate task, not blocking initial implementation.
- **No SidekiqUniqueJobs lock (yet).** Noted in the spec as an edge case for concurrent execution. Not implemented in v1 since we run a single Sidekiq process.

### Alternatives considered

1. **Extend `AutomationRule` with a `schedule` field** -- Would pollute the event-based model with time-based concerns. Separate model is cleaner and avoids upstream rebase conflicts.
2. **Use Chatwoot Enterprise's scheduled rules** -- Violates the clean-room constraint.
3. **External cron service (AWS EventBridge / standalone scheduler)** -- Adds infrastructure complexity. Sidekiq-cron is already in the stack.
4. **Cron expressions instead of intervals** -- More flexible but harder to validate and explain to non-technical users. Interval is sufficient for all current Freshdesk Supervisor patterns.

### Condition/action schemas

**Condition object:**
```json
{
  "field": "last_activity_at",
  "operator": "older_than",
  "value": "48",
  "unit": "hours"
}
```

Supported fields: `status`, `priority`, `assignee_id`, `team_id`, `inbox_id`, `label`, `created_at`, `last_activity_at`, `first_reply_created_at`, `waiting_since`, `snoozed_until`, `custom_attributes.*`.

Supported operators: `equal_to`, `not_equal_to`, `is_present`, `is_not_present`, `contains`, `not_contains`, `older_than`, `newer_than`.

**Action object:**
```json
{ "action_type": "add_label", "value": "stale" }
```

Supported actions: `assign_team`, `assign_agent`, `unassign_agent`, `add_label`, `remove_label`, `change_status`, `change_priority`, `send_notification`, `add_note`, `send_webhook`.

### Data model

| Table | Purpose | Key columns |
|-------|---------|-------------|
| `overlay_scheduled_rules` | Rule definition | name, conditions (JSONB), actions (JSONB), check_interval_minutes, enabled, last_evaluated_at, last_match_count, account_id |
| `overlay_scheduled_rule_executions` | Execution log | scheduled_rule_id, conversations_matched, conversations_acted, errors (JSONB), started_at, finished_at, account_id |

### Service architecture

| Service | Responsibility |
|---------|---------------|
| `Overlay::ScheduledRules::EvaluateService` | Walk due rules, build AR queries from conditions, apply actions, log executions |
| `Overlay::ScheduledRules::ActionApplicator` | Apply a single action to a single conversation. Isolated for testability. |
| `Overlay::ScheduledRules::EvaluateJob` | Sidekiq cron (every 5 min, low queue). Delegates to EvaluateService. |

### API

| Method | Path | Auth | Description |
|--------|------|------|-------------|
| GET | `/api/v1/accounts/:id/overlay/scheduled_rules` | Admin or automation_manage | List rules |
| GET | `/api/v1/accounts/:id/overlay/scheduled_rules/:id` | Admin or automation_manage | Show rule + last 20 executions |
| POST | `/api/v1/accounts/:id/overlay/scheduled_rules` | Admin or automation_manage | Create rule |
| PATCH | `/api/v1/accounts/:id/overlay/scheduled_rules/:id` | Admin or automation_manage | Update rule |
| DELETE | `/api/v1/accounts/:id/overlay/scheduled_rules/:id` | Admin or automation_manage | Delete rule |
| POST | `/api/v1/accounts/:id/overlay/scheduled_rules/:id/toggle` | Admin or automation_manage | Toggle enabled/disabled |
| POST | `/api/v1/accounts/:id/overlay/scheduled_rules/:id/execute_now` | Admin only | Manual trigger |

### Security

- **Pundit policy:** `Overlay::ScheduledRulePolicy` -- admin or `automation_manage` for CRUD/toggle, admin-only for `execute_now`.
- **Account scoping:** All controller queries scope to `Current.account.overlay_scheduled_rules`.
- **SQL injection prevention:** All condition values parameterized. Custom attribute keys validated with `/\Acustom_attributes\.\w+\z/`. LIKE patterns sanitized.
- **SSRF prevention:** Webhook URLs must be HTTPS. Private IP resolution (10.x, 192.168.x, 127.x, 172.16-31.x) rejected via `Resolv` + `IPAddr#private?`.
- **Safety limit:** Max 500 conversations per rule per run. Prevents runaway rules.
- **`SECURITY: Security maintainer must review` comment** on `scheduled_rule_policy.rb`.

### File inventory

**New files (overlay/):**

*Backend:*
- `app/models/overlay/scheduled_rule.rb` -- rule model with JSONB validation, scopes
- `app/models/overlay/scheduled_rule_execution.rb` -- execution log model
- `app/services/overlay/scheduled_rules/evaluate_service.rb` -- condition evaluator + orchestrator
- `app/services/overlay/scheduled_rules/action_applicator.rb` -- action executor with SSRF protection
- `app/jobs/overlay/scheduled_rules/evaluate_job.rb` -- Sidekiq cron job
- `app/controllers/api/v1/accounts/overlay/scheduled_rules_controller.rb` -- REST CRUD + toggle + execute_now
- `app/policies/overlay/scheduled_rule_policy.rb` -- Pundit policy
- `config/routes/overlay_scheduled_rules.rb` -- route snippet reference
- `config/schedule_scheduled_rules.yml` -- sidekiq-cron entry reference
- `db/migrate/20260415000001_overlay_scheduled_create_scheduled_rules.rb` -- rules table
- `db/migrate/20260415000002_overlay_scheduled_create_rule_executions.rb` -- executions table

*Spec files:*
- `spec/overlay/models/scheduled_rule_spec.rb` -- 16 tests (validations, scopes, associations, custom_attributes.*)
- `spec/overlay/services/scheduled_rules/evaluate_service_spec.rb` -- 10 tests (7 Freshdesk Supervisor patterns + edge cases)
- `spec/overlay/services/scheduled_rules/action_applicator_spec.rb` -- 13 tests (10 action types + interpolation + 2 security)
- `spec/overlay/jobs/evaluate_job_spec.rb` -- 2 tests (delegation + queue)
- `spec/overlay/controllers/scheduled_rules_controller_spec.rb` -- 12 tests (CRUD, auth, scoping, validation)

**Files to modify in the Chatwoot fork (when integrating):**
- `app/models/account.rb` -- add `has_many :overlay_scheduled_rules, class_name: 'Overlay::ScheduledRule', dependent: :destroy`
- `config/routes.rb` -- add `namespace :overlay { resources :scheduled_rules { member { post :toggle; post :execute_now } } }` inside accounts scope
- `config/schedule.yml` -- add cron entry for `Overlay::ScheduledRules::EvaluateJob`

### Test coverage

- **Model:** 16 tests (validations, scopes, associations, custom attribute fields)
- **EvaluateService:** 10 tests (stale reopen, no-first-reply escalation, unattended reassign, VIP routing, non-matching unaffected, disabled skip, not-due skip, multi-action, error resilience, execution logging)
- **ActionApplicator:** 13 tests (assign_team, assign_agent, unassign_agent, add_label, remove_label, change_status, change_priority, send_notification, add_note, send_webhook, interpolation, HTTPS enforcement, private IP rejection)
- **Job:** 2 tests (delegation, queue)
- **Controller:** 12 tests (index, create, update, delete, toggle, execute_now, automation_manage access, agent deny, admin-only execute_now, cross-account isolation, invalid conditions 422, invalid actions 422)
- **Total:** 53 backend tests

**Correction (2026-06-11):** The "Safety limit: 500 conversations per rule per run. Overflow is logged and picked up on the next run." claim above implies idempotent behavior at the overflow boundary. This is **wrong**. The revival audit (2026-06-11, §4 H4) found that when a rule matches >500 conversations, the **spillover (conversations 501+) receive duplicate non-idempotent actions** (add_note, send_webhook, send_notification) on every subsequent sweep until the match count drops below 500. There is no per-(rule, conversation, window) idempotency key. Fix required before production: single materialized id-list per run, mandatory lower-bound filter, run lock, per-(rule,conversation,window) idempotency key (FP-2 fix-pack item 4 in `12-revival-spec.md`). The "No SidekiqUniqueJobs lock" note in "What we chose NOT to build" is similarly insufficient — the dedup gap is at the action level, not just the job level.

**Column name correction (2026-06-11):** Two column names in the fork differ from this overlay snapshot. The authoritative names (as of fork `b757518`) are: `sso_default_role` (not `default_role`) and `execution_errors` (not `errors`). Both were renamed 2026-04-13 to avoid ActiveRecord namespace clashes. Any code or migration referencing the old names must use the fork's names.
