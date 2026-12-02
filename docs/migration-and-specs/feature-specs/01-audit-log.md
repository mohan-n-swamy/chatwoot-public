---
date: 2026-04-12
plan_id: F1
title: "Feature Spec: Audit Log via audited gem"
status: draft
track: overlay
wall_clock_hours: 15
risk_level: low
dependencies:
  - "00-master-plan.md (locked)"
  - "04-testing-strategy.md (test patterns)"
  - "Gemfile: audited gem added"
feeds_into:
  - "01-multi-agent-execution.md (Sonnet loop config)"
  - "03-pr-workflow.md (PR: feature/audit-log)"
branch: feature/audit-log
parent: "[[00-master-plan]]"
---

# Feature Spec: Audit Log

**Purpose:** Record all admin-significant model changes with before/after snapshots. Expose via admin-only API and Settings UI.

**Gem:** `audited` (`collectiveidea/audited`, MIT). Generates an `audits` table and provides `audited` class macro for opt-in per model.

**Reference (read-only, do NOT copy):** `../chatwoot-upstream/enterprise/app/models/enterprise/audit_log.rb`, `enterprise/app/controllers/api/v1/accounts/audit_logs_controller.rb`, `enterprise/app/models/enterprise/audit/*.rb`.

---

## 1. Data Model

### 1.1 audits table (gem-provided migration)

Run `rails generate audited:install` to create the migration. The gem creates:

```
audits
  id              :bigint       PK
  auditable_type  :string       NOT NULL  -- polymorphic (e.g. "Account", "User")
  auditable_id    :bigint       NOT NULL
  associated_type :string                 -- parent association (optional)
  associated_id   :bigint
  user_type       :string                 -- who did it
  user_id         :bigint
  username        :string                 -- fallback if no user object
  action          :string       NOT NULL  -- "create", "update", "destroy"
  audited_changes :jsonb                  -- before/after diff
  version         :integer      default 0
  comment         :text
  remote_address  :string                 -- request IP
  request_uuid    :string                 -- groups changes within one request
  created_at      :datetime     NOT NULL
```

Indexes (gem adds): `auditable_type + auditable_id + version`, `associated_type + associated_id`, `user_id + user_type`, `request_uuid`, `created_at`.

**Migration file:** `db/migrate/<timestamp>_overlay_audit_install_audited.rb`

### 1.2 No additional Overlay:: models needed

The `audited` gem's `Audited::Audit` model is sufficient. No custom `Overlay::AuditEvent` model needed unless we later want aggregation/summary views.

---

## 2. Model Integration

Add `audited` macro to each model. Use `only:` or `except:` to control which columns are tracked. Exclude high-churn/noisy columns.

### 2.1 Models to audit and their config

| Model | File path | Config | Rationale |
|-------|-----------|--------|-----------|
| `Account` | `app/models/account.rb` | `audited only: [:name, :locale, :domain, :support_email, :auto_resolve_duration, :limits]` | Track account-level config changes |
| `User` | `app/models/user.rb` | `audited only: [:name, :email, :type], except: [:password_digest, :encrypted_password, :tokens, :sign_in_count, :current_sign_in_at, :last_sign_in_at]` | Track identity changes, never passwords |
| `AccountUser` | `app/models/account_user.rb` | `audited only: [:role, :availability, :auto_offline], associated_with: :account` | Track role changes (critical for security audit trail) |
| `Inbox` | `app/models/inbox.rb` | `audited only: [:name, :enable_auto_assignment, :auto_assignment_config, :greeting_enabled, :greeting_message, :working_hours_enabled, :timezone, :csat_survey_enabled], associated_with: :account` | Track inbox config changes |
| `InboxMember` | `app/models/inbox_member.rb` | `audited associated_with: :inbox` | Track agent assignment to inboxes |
| `Team` | `app/models/team.rb` | `audited only: [:name, :description, :allow_auto_assign], associated_with: :account` | Track team config |
| `TeamMember` | `app/models/team_member.rb` | `audited associated_with: :team` | Track team membership changes |
| `Macro` | `app/models/macro.rb` | `audited only: [:name, :actions, :visibility], associated_with: :account` | Track automation macro changes |
| `AutomationRule` | `app/models/automation_rule.rb` | `audited only: [:name, :description, :event_name, :conditions, :actions, :active], associated_with: :account` | Track automation rule changes |
| `AgentBot` | `app/models/agent_bot.rb` | `audited only: [:name, :description, :outgoing_url], associated_with: :account` | Track bot config |
| `Webhook` | `app/models/webhook.rb` | `audited only: [:url, :subscriptions], associated_with: :account` | Track webhook endpoints |
| `CannedResponse` | `app/models/canned_response.rb` | `audited only: [:short_code, :content], associated_with: :account` | Track template changes |
| `CustomAttributeDefinition` | `app/models/custom_attribute_definition.rb` | `audited only: [:attribute_display_name, :attribute_display_type, :attribute_key, :attribute_model], associated_with: :account` | Track schema changes |

**Any Overlay:: models added later** (SlaPolicy, ScheduledRule, etc.) will also get `audited` — add when those features land.

### 2.2 Implementation pattern per model

For each model, add a single line inside the class body. Example for `Account`:

```ruby
# app/models/account.rb
class Account < ApplicationRecord
  audited only: [:name, :locale, :domain, :support_email, :auto_resolve_duration, :limits]
  # ... rest of existing model code unchanged
end
```

For models with `associated_with`, example for `Inbox`:

```ruby
# app/models/inbox.rb
class Inbox < ApplicationRecord
  audited only: [:name, :enable_auto_assignment, :auto_assignment_config,
                 :greeting_enabled, :greeting_message, :working_hours_enabled,
                 :timezone, :csat_survey_enabled],
         associated_with: :account
  # ... rest of existing model code unchanged
end
```

### 2.3 Audited initializer config

```ruby
# config/initializers/audited.rb
Audited.config do |config|
  config.audit_class = Audited::Audit
  config.max_audits = 50  # per record, prevent unbounded growth
end
```

File path: `config/initializers/overlay_audited.rb`

### 2.4 Controller current_user for audits

`audited` auto-detects `current_user` from the controller. Chatwoot uses `devise_token_auth` which sets `current_user` on authenticated requests. No extra wiring needed — verify in tests.

---

## 3. Service Layer

No dedicated service class needed for basic audit log. The `audited` gem handles record creation automatically via ActiveRecord callbacks.

**Future enhancement (not in v1):** `Overlay::AuditLog::ExportService` for CSV export. Defer to post-cutover.

---

## 4. Controller

### 4.1 AuditLogsController

```ruby
# app/controllers/api/v1/accounts/overlay/audit_logs_controller.rb
module Api::V1::Accounts::Overlay
  class AuditLogsController < Api::V1::Accounts::BaseController
    before_action :check_authorization

    def index
      # returns paginated, filtered audit log entries
    end

    def show
      # returns single audit entry with full diff
    end

    private

    def check_authorization
      authorize :audit_log
    end

    def audit_logs
      @audit_logs ||= Audited::Audit
        .where(auditable_type: allowed_auditable_types)
        .where(account_scope_condition)
        .order(created_at: :desc)
    end

    def filtered_audit_logs
      scope = audit_logs
      scope = scope.where(auditable_type: params[:auditable_type]) if params[:auditable_type].present?
      scope = scope.where(user_id: params[:user_id]) if params[:user_id].present?
      scope = scope.where(action: params[:action_type]) if params[:action_type].present?
      scope = scope.where(created_at: date_range) if params[:since].present? || params[:until].present?
      scope
    end

    def allowed_auditable_types
      %w[Account User AccountUser Inbox InboxMember Team TeamMember
         Macro AutomationRule AgentBot Webhook CannedResponse
         CustomAttributeDefinition]
    end

    def account_scope_condition
      # Scope to current account via associated records
      # Account-owned models have account_id; AccountUser/InboxMember etc. are scoped via joins
    end

    def date_range
      start_date = params[:since] ? Time.zone.parse(params[:since]) : 90.days.ago
      end_date = params[:until] ? Time.zone.parse(params[:until]) : Time.zone.now
      start_date..end_date
    end
  end
end
```

### 4.2 Action signatures

| Action | HTTP | Path | Params | Response |
|--------|------|------|--------|----------|
| `index` | GET | `/api/v1/accounts/:account_id/overlay/audit_logs` | `?auditable_type=Inbox&user_id=5&action_type=update&since=2026-04-01&until=2026-04-12&page=1` | Paginated JSON array of audit entries |
| `show` | GET | `/api/v1/accounts/:account_id/overlay/audit_logs/:id` | — | Single audit entry with full `audited_changes` diff |

### 4.3 Response format

```json
{
  "data": [
    {
      "id": 1234,
      "auditable_type": "Inbox",
      "auditable_id": 7,
      "auditable_name": "WhatsApp Production",
      "user": { "id": 3, "name": "Mohan N" },
      "action": "update",
      "audited_changes": {
        "enable_auto_assignment": [true, false]
      },
      "version": 5,
      "remote_address": "10.0.1.42",
      "created_at": "2026-04-12T14:30:00Z"
    }
  ],
  "meta": { "page": 1, "total_pages": 12, "total_count": 234 }
}
```

---

## 5. Routes

```ruby
# config/routes.rb — inside the accounts scope block
# === COMMUNITY OVERLAY: Audit Log (start) ===
namespace :overlay do
  resources :audit_logs, only: [:index, :show]
end
# === COMMUNITY OVERLAY: Audit Log (end) ===
```

Place inside the existing `resources :accounts ... do` block, within `scope module: :accounts do`.

---

## 6. Pundit Policy

```ruby
# app/policies/overlay/audit_log_policy.rb
module Overlay
  class AuditLogPolicy < ApplicationPolicy
    def index?
      @account_user.administrator?
    end

    def show?
      @account_user.administrator?
    end

    class Scope < ApplicationPolicy::Scope
      def resolve
        # Only admins can see audit logs; scope to current account
        if @account_user.administrator?
          scope.all
        else
          scope.none
        end
      end
    end
  end
end
```

**Security note:** Only administrators can view audit logs. No agent-level access. This is non-negotiable.

---

## 7. Frontend

### 7.1 Component tree

```
app/javascript/dashboard/components-next/overlay/audit-log/
  AuditLogIndex.vue          -- main page component (table + filters)
  AuditLogFilters.vue        -- filter bar (type dropdown, user dropdown, date range)
  AuditLogTable.vue          -- data table with columns
  AuditLogRow.vue            -- single row with expandable diff view
  AuditLogDiffView.vue       -- before/after JSON diff display
  useAuditLogs.js            -- composable: fetch, paginate, filter
```

### 7.2 Pinia store

```
app/javascript/dashboard/store-next/overlay/auditLogs.js
```

State: `{ records: [], meta: {}, filters: {}, loading: false }`
Actions: `fetchAuditLogs(accountId, filters, page)`, `fetchAuditLog(accountId, id)`
Getters: `filteredRecords`, `totalPages`

### 7.3 Route registration

```javascript
// app/javascript/dashboard/routes/dashboard/settings/overlay/auditLog.routes.js
export default {
  path: 'overlay-audit-log',
  name: 'overlay_audit_log',
  meta: { permissions: ['administrator'] },
  component: () => import('../../../components-next/overlay/audit-log/AuditLogIndex.vue'),
};
```

Register in `app/javascript/dashboard/routes/dashboard/settings/settings.routes.js` inside the children array.

### 7.4 Settings sidebar entry

Add to the settings sidebar navigation (in the relevant sidebar config) under a new "Overlay" section:

```javascript
{
  icon: 'clipboard-list',
  label: 'AUDIT_LOG',
  toState: 'overlay_audit_log',
  toStateName: 'overlay_audit_log',
  showOnlyToAdmins: true,
}
```

### 7.5 UI behavior

- **Table columns:** Timestamp, User, Action (create/update/destroy badge), Model Type, Model Name, Changes Summary
- **Expandable row:** Click to see full `audited_changes` diff (before → after)
- **Filters:** Dropdown for model type (all types listed in `allowed_auditable_types`), user dropdown (fetched from agents API), action type (create/update/destroy), date range picker
- **Pagination:** 25 rows per page, standard Chatwoot pagination component
- **Empty state:** "No audit log entries found" with filter reset link
- **Loading state:** Skeleton rows while fetching

---

## 8. Test Matrix

### 8.1 Model specs (`spec/overlay/models/`)

| Test file | Test description | Assertion |
|-----------|-----------------|-----------|
| `spec/overlay/models/audit_integration_spec.rb` | Account update creates audit row | `expect { account.update(name: 'new') }.to change(Audited::Audit, :count).by(1)` |
| same file | AccountUser role change is audited | `expect(audit.audited_changes).to include('role')` |
| same file | User password change is NOT audited | `expect(audit.audited_changes.keys).not_to include('encrypted_password')` |
| same file | Inbox config change records before/after | `expect(audit.audited_changes['enable_auto_assignment']).to eq([true, false])` |
| same file | InboxMember create is audited with inbox association | `expect(audit.associated).to eq(inbox)` |
| same file | Team name change is audited | verify `audited_changes` contains `name` |
| same file | Macro actions change is audited | verify `audited_changes` contains `actions` |
| same file | AutomationRule enable/disable is audited | verify `audited_changes` contains `active` |
| same file | AgentBot outgoing_url change is audited | verify `audited_changes` contains `outgoing_url` |
| same file | Webhook url change is audited | verify `audited_changes` contains `url` |
| same file | CannedResponse content change is audited | verify `audited_changes` contains `content` |
| same file | CustomAttributeDefinition change is audited | verify `audited_changes` contains relevant field |
| same file | Destroying a model creates audit with action "destroy" | `expect(audit.action).to eq('destroy')` |
| same file | `max_audits` config limits per-record audit count | Create 60 updates, verify only 50 audits exist |

### 8.2 Controller specs (`spec/overlay/controllers/`)

| Test file | Test description | Assertion |
|-----------|-----------------|-----------|
| `spec/overlay/controllers/audit_logs_controller_spec.rb` | Admin can list audit logs | `expect(response).to have_http_status(:ok)` |
| same file | Agent gets 403 on audit log index | `expect(response).to have_http_status(:unauthorized)` |
| same file | Audit logs are scoped to current account | Other account's audits not in response |
| same file | Filter by auditable_type works | Only matching type in response |
| same file | Filter by user_id works | Only matching user's audits in response |
| same file | Filter by date range works | Only audits within range returned |
| same file | Filter by action_type works | Only create/update/destroy as specified |
| same file | Pagination returns correct page | Verify `meta.page` and `meta.total_pages` |
| same file | Show returns single audit with full changes | Verify `audited_changes` present |
| same file | Show for audit from different account returns 404 | Cross-account isolation |

### 8.3 Frontend specs (Vitest)

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/frontend/audit-log/AuditLogIndex.spec.js` | Renders table with audit entries |
| same file | Filter changes trigger API refetch |
| same file | Pagination controls work |
| `spec/overlay/frontend/audit-log/AuditLogDiffView.spec.js` | Renders before/after diff correctly |
| `spec/overlay/frontend/audit-log/useAuditLogs.spec.js` | Composable fetches and paginates |

---

## 9. Edge Cases

1. **Bulk operations:** If an admin bulk-updates 50 inbox members, 50 audit rows are created (one per record). This is correct behavior but may be noisy in the UI. The `request_uuid` groups them — consider a "grouped by request" view in v2.
2. **System-initiated changes:** Sidekiq jobs and automation rules that modify records will have `user_id: nil` in the audit. Display as "System" in the UI.
3. **Soft-deleted records:** Chatwoot doesn't use soft deletes extensively. `audited` records the destroy action. If the auditable record is deleted, `Audited::Audit` records persist (they don't cascade delete).
4. **Migration data:** Existing records before `audited` is installed will have no audit trail. First audit version = 1 after install. Document this in release notes.
5. **Large audited_changes:** JSONB columns (like `automation_rule.actions`) can produce large diffs. Cap display at 10KB in the frontend diff view; show "Diff too large, download full" link.

---

## 10. Upstream Rebase Impact Assessment

**Risk: VERY LOW.**

- We are adding `audited` lines to existing models — single-line additions. Rebase conflicts will be trivial (just re-add the line if the model file changed).
- The controller is in a new namespace (`overlay/`) so no conflict with upstream controllers.
- The policy is in a new namespace (`overlay/`) so no conflict with upstream policies.
- The Vue components are in `components-next/overlay/` — no conflict with upstream frontend.
- The route is in a clearly-marked overlay block — easy to re-add after rebase.
- The `audited` gem's migration is a standalone table — no conflict with upstream schema.

**Rebase action:** After rebase, verify each model file still has the `audited` line. If upstream moved or renamed a model, move the `audited` line accordingly.

---

## 11. Security Considerations

1. **Admin-only access:** Pundit policy restricts all audit log endpoints to administrators. No agent access.
2. **No password/token data in audits:** `except:` config on User model excludes `password_digest`, `encrypted_password`, `tokens`. Verify in model spec.
3. **Account scoping:** Audit logs are scoped to the current account. Cross-account data leak = critical vulnerability. Test explicitly.
4. **IP logging:** `remote_address` is logged automatically by `audited`. Ensure this does not violate any data retention policy (default: keep forever; add a cleanup job later if needed).
5. **Rate limiting:** Audit log index endpoint should respect existing Chatwoot rate limiting. No special treatment needed.
6. **No audit log of audit log access:** v1 does not log who viewed the audit log. Consider for v2 if compliance requires it.

---

## 12. Definition of Done

- [ ] `audited` gem added to Gemfile and `bundle install` passes
- [ ] Migration for `audits` table runs cleanly
- [ ] All 14 models listed in section 2.1 have `audited` macro with correct `only:`/`except:` config
- [ ] `overlay_audited.rb` initializer in place with `max_audits: 50`
- [ ] `AuditLogsController` in `app/controllers/api/v1/accounts/overlay/` with `index` and `show`
- [ ] `AuditLogPolicy` in `app/policies/overlay/` — admin-only
- [ ] Routes added in clearly-marked overlay block
- [ ] All model specs pass (14 models audited, password exclusion verified, max_audits tested)
- [ ] All controller specs pass (auth, scoping, filtering, pagination, cross-account isolation)
- [ ] Vue `AuditLogIndex` page renders in Settings with filter bar, table, pagination
- [ ] Vue diff view shows before/after correctly for JSONB fields
- [ ] Vitest frontend specs pass
- [ ] Mohan has read the Pundit policy file end-to-end
- [ ] No sensitive data (passwords, tokens) appears in any audit record (manual spot-check)
- [ ] `OVERLAY.md` entry written with rationale and file inventory
