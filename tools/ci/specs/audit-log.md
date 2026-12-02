# Spec: Audit Log (Track A)

**Goal:** Record all admin-significant model changes with before/after snapshots using the `audited` gem. Expose via admin-only API and Settings UI.

**Branch:** `feature/audit-log` (from `community-overlay`)

**Estimated wall-clock:** 15 hours

**Risk:** Low

---

## What you are building

An audit trail that tracks creates, updates, and destroys on 14 key models. The `audited` gem (MIT, `collectiveidea/audited`) does the heavy lifting -- it creates an `audits` table and provides an `audited` class macro. You add one line per model, build a read-only API controller, a Pundit policy, and a Vue settings page.

**Do NOT copy any code from `../chatwoot-upstream/enterprise/`.** Read it for reference patterns only.

---

## Implementation order (TDD)

Execute these steps in order. Write tests FIRST (red), then implement (green), then refactor.

### Phase 1: Gem + migration + initializer

1. Add `gem 'audited', '~> 5.7'` to `Gemfile`, run `bundle install`.
2. Generate the audited migration: `rails generate audited:install`. Rename the migration file to `db/migrate/<timestamp>_overlay_audit_install_audited.rb`.
3. Create the initializer.

**File: `config/initializers/overlay_audited.rb`**
```ruby
Audited.config do |config|
  config.audit_class = Audited::Audit
  config.max_audits = 50  # per record, prevent unbounded growth
end
```

### Phase 2: Model integration (write tests first)

**Test file: `spec/overlay/models/audit_integration_spec.rb`**

Write these tests BEFORE adding `audited` to any model:

| # | Test description | Assertion |
|---|-----------------|-----------|
| 1 | Account update creates audit row | `expect { account.update(name: 'new') }.to change(Audited::Audit, :count).by(1)` |
| 2 | AccountUser role change is audited | `expect(audit.audited_changes).to include('role')` |
| 3 | User password change is NOT audited | `expect(audit.audited_changes.keys).not_to include('encrypted_password')` |
| 4 | Inbox config change records before/after | `expect(audit.audited_changes['enable_auto_assignment']).to eq([true, false])` |
| 5 | InboxMember create is audited with inbox association | `expect(audit.associated).to eq(inbox)` |
| 6 | Team name change is audited | verify `audited_changes` contains `name` |
| 7 | Macro actions change is audited | verify `audited_changes` contains `actions` |
| 8 | AutomationRule enable/disable is audited | verify `audited_changes` contains `active` |
| 9 | AgentBot outgoing_url change is audited | verify `audited_changes` contains `outgoing_url` |
| 10 | Webhook url change is audited | verify `audited_changes` contains `url` |
| 11 | CannedResponse content change is audited | verify `audited_changes` contains `content` |
| 12 | CustomAttributeDefinition change is audited | verify `audited_changes` contains relevant field |
| 13 | Destroying a model creates audit with action "destroy" | `expect(audit.action).to eq('destroy')` |
| 14 | `max_audits` config limits per-record audit count | Create 60 updates, verify only 50 audits exist for that record |

Now add the `audited` macro to each model. Add a SINGLE LINE inside each class body. Do not change any other code in the model file.

**Exact config per model:**

| Model | File | Line to add |
|-------|------|-------------|
| `Account` | `app/models/account.rb` | `audited only: [:name, :locale, :domain, :support_email, :auto_resolve_duration, :limits]` |
| `User` | `app/models/user.rb` | `audited only: [:name, :email, :type], except: [:password_digest, :encrypted_password, :tokens, :sign_in_count, :current_sign_in_at, :last_sign_in_at]` |
| `AccountUser` | `app/models/account_user.rb` | `audited only: [:role, :availability, :auto_offline], associated_with: :account` |
| `Inbox` | `app/models/inbox.rb` | `audited only: [:name, :enable_auto_assignment, :auto_assignment_config, :greeting_enabled, :greeting_message, :working_hours_enabled, :timezone, :csat_survey_enabled], associated_with: :account` |
| `InboxMember` | `app/models/inbox_member.rb` | `audited associated_with: :inbox` |
| `Team` | `app/models/team.rb` | `audited only: [:name, :description, :allow_auto_assign], associated_with: :account` |
| `TeamMember` | `app/models/team_member.rb` | `audited associated_with: :team` |
| `Macro` | `app/models/macro.rb` | `audited only: [:name, :actions, :visibility], associated_with: :account` |
| `AutomationRule` | `app/models/automation_rule.rb` | `audited only: [:name, :description, :event_name, :conditions, :actions, :active], associated_with: :account` |
| `AgentBot` | `app/models/agent_bot.rb` | `audited only: [:name, :description, :outgoing_url], associated_with: :account` |
| `Webhook` | `app/models/webhook.rb` | `audited only: [:url, :subscriptions], associated_with: :account` |
| `CannedResponse` | `app/models/canned_response.rb` | `audited only: [:short_code, :content], associated_with: :account` |
| `CustomAttributeDefinition` | `app/models/custom_attribute_definition.rb` | `audited only: [:attribute_display_name, :attribute_display_type, :attribute_key, :attribute_model], associated_with: :account` |

Run the model specs. All 14 should go green.

### Phase 3: Pundit policy (write test first)

**Test file: `spec/overlay/policies/audit_log_policy_spec.rb`**

Tests to write:
- Admin can call index? -> true
- Admin can call show? -> true
- Agent gets index? -> false
- Agent gets show? -> false
- Scope resolves to all for admin
- Scope resolves to none for agent

**File: `app/policies/overlay/audit_log_policy.rb`**
```ruby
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

### Phase 4: Controller (write tests first)

**Test file: `spec/overlay/controllers/audit_logs_controller_spec.rb`**

| # | Test description | Assertion |
|---|-----------------|-----------|
| 1 | Admin can list audit logs | `expect(response).to have_http_status(:ok)` |
| 2 | Agent gets 403 on audit log index | `expect(response).to have_http_status(:unauthorized)` |
| 3 | Audit logs are scoped to current account | Other account's audits NOT in response |
| 4 | Filter by auditable_type works | Only matching type in response |
| 5 | Filter by user_id works | Only matching user's audits in response |
| 6 | Filter by date range works | Only audits within range returned |
| 7 | Filter by action_type works | Only create/update/destroy as specified |
| 8 | Pagination returns correct page | Verify `meta.page` and `meta.total_pages` |
| 9 | Show returns single audit with full changes | Verify `audited_changes` present |
| 10 | Show for audit from different account returns 404 | Cross-account isolation |

**File: `app/controllers/api/v1/accounts/overlay/audit_logs_controller.rb`**
```ruby
module Api::V1::Accounts::Overlay
  class AuditLogsController < Api::V1::Accounts::BaseController
    before_action :check_authorization

    ALLOWED_AUDITABLE_TYPES = %w[
      Account User AccountUser Inbox InboxMember Team TeamMember
      Macro AutomationRule AgentBot Webhook CannedResponse
      CustomAttributeDefinition
    ].freeze

    def index
      @audit_logs = filtered_audit_logs.page(params[:page]).per(25)
      render json: {
        data: @audit_logs.map { |a| serialize_audit(a) },
        meta: {
          page: @audit_logs.current_page,
          total_pages: @audit_logs.total_pages,
          total_count: @audit_logs.total_count
        }
      }
    end

    def show
      @audit = account_scoped_audits.find(params[:id])
      render json: { data: serialize_audit(@audit) }
    end

    private

    def check_authorization
      authorize :audit_log, policy_class: Overlay::AuditLogPolicy
    end

    def account_scoped_audits
      Audited::Audit
        .where(auditable_type: ALLOWED_AUDITABLE_TYPES)
        .where(account_scope_condition)
    end

    def filtered_audit_logs
      scope = account_scoped_audits.order(created_at: :desc)
      scope = scope.where(auditable_type: params[:auditable_type]) if params[:auditable_type].present?
      scope = scope.where(user_id: params[:user_id]) if params[:user_id].present?
      scope = scope.where(action: params[:action_type]) if params[:action_type].present?
      scope = scope.where(created_at: date_range) if params[:since].present? || params[:until].present?
      scope
    end

    def account_scope_condition
      # Auditable records that belong to the current account
      # For Account model, auditable_id IS the account_id
      # For associated models, the associated_id points to the account
      # Use a union approach: direct account match OR associated account match
      Audited::Audit.arel_table[:auditable_type].eq('Account')
        .and(Audited::Audit.arel_table[:auditable_id].eq(Current.account.id))
        .or(
          Audited::Audit.arel_table[:associated_type].eq('Account')
            .and(Audited::Audit.arel_table[:associated_id].eq(Current.account.id))
        )
    end

    def date_range
      start_date = params[:since] ? Time.zone.parse(params[:since]) : 90.days.ago
      end_date = params[:until] ? Time.zone.parse(params[:until]) : Time.zone.now
      start_date..end_date
    end

    def serialize_audit(audit)
      {
        id: audit.id,
        auditable_type: audit.auditable_type,
        auditable_id: audit.auditable_id,
        auditable_name: audit.auditable&.try(:name) || audit.auditable&.try(:short_code) || "#{audit.auditable_type}##{audit.auditable_id}",
        user: audit.user ? { id: audit.user.id, name: audit.user.name } : { id: nil, name: 'System' },
        action: audit.action,
        audited_changes: audit.audited_changes,
        version: audit.version,
        remote_address: audit.remote_address,
        request_uuid: audit.request_uuid,
        created_at: audit.created_at.iso8601
      }
    end
  end
end
```

### Phase 5: Routes

**File: `config/routes.rb`** -- add inside the existing `resources :accounts ... do` block, within `scope module: :accounts do`:

```ruby
# === COMMUNITY OVERLAY: Audit Log (start) ===
namespace :overlay do
  resources :audit_logs, only: [:index, :show]
end
# === COMMUNITY OVERLAY: Audit Log (end) ===
```

Resulting paths:
- `GET /api/v1/accounts/:account_id/overlay/audit_logs` -> `#index`
- `GET /api/v1/accounts/:account_id/overlay/audit_logs/:id` -> `#show`

Query params for index: `auditable_type`, `user_id`, `action_type`, `since`, `until`, `page`

### Phase 6: Frontend

**Vue component files to create:**

```
app/javascript/dashboard/components-next/overlay/audit-log/
  AuditLogIndex.vue          -- main page: table + filters + pagination
  AuditLogFilters.vue        -- filter bar: type dropdown, user dropdown, date range
  AuditLogTable.vue          -- data table with columns
  AuditLogRow.vue            -- single row, expandable on click to show diff
  AuditLogDiffView.vue       -- before/after JSON diff display
  useAuditLogs.js            -- composable: fetch, paginate, filter
```

**Pinia store:**
```
app/javascript/dashboard/store-next/overlay/auditLogs.js
```

State: `{ records: [], meta: {}, filters: {}, loading: false }`
Actions: `fetchAuditLogs(accountId, filters, page)`, `fetchAuditLog(accountId, id)`
Getters: `filteredRecords`, `totalPages`

**Route file:**
```
app/javascript/dashboard/routes/dashboard/settings/overlay/auditLog.routes.js
```

```javascript
export default {
  path: 'overlay-audit-log',
  name: 'overlay_audit_log',
  meta: { permissions: ['administrator'] },
  component: () => import('../../../components-next/overlay/audit-log/AuditLogIndex.vue'),
};
```

Register in `app/javascript/dashboard/routes/dashboard/settings/settings.routes.js` inside the children array.

**Settings sidebar entry** (add in the relevant sidebar config under an "Overlay" section):
```javascript
{
  icon: 'clipboard-list',
  label: 'AUDIT_LOG',
  toState: 'overlay_audit_log',
  toStateName: 'overlay_audit_log',
  showOnlyToAdmins: true,
}
```

**UI behavior:**
- Table columns: Timestamp, User, Action (create/update/destroy badge), Model Type, Model Name, Changes Summary
- Expandable row: click to see full `audited_changes` diff (before -> after for updates; full record for creates)
- Filters: model type dropdown (all 14 types), user dropdown (from agents API), action type (create/update/destroy), date range picker
- Pagination: 25 rows per page, standard Chatwoot pagination component
- Empty state: "No audit log entries found" with filter reset link
- Loading state: skeleton rows while fetching
- Cap diff display at 10KB in the frontend; show "Diff too large, download full" link for JSONB fields

**Frontend test files (Vitest):**

| File | Tests |
|------|-------|
| `spec/overlay/frontend/audit-log/AuditLogIndex.spec.js` | Renders table with audit entries; filter changes trigger API refetch; pagination controls work |
| `spec/overlay/frontend/audit-log/AuditLogDiffView.spec.js` | Renders before/after diff correctly for simple fields and JSONB fields |
| `spec/overlay/frontend/audit-log/useAuditLogs.spec.js` | Composable fetches and paginates; handles empty results |

---

## API response format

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
      "request_uuid": "abc-123",
      "created_at": "2026-04-12T14:30:00Z"
    }
  ],
  "meta": { "page": 1, "total_pages": 12, "total_count": 234 }
}
```

---

## Edge cases to handle

1. **Bulk operations:** 50 inbox member updates = 50 audit rows. Correct. `request_uuid` groups them. Consider a "grouped by request" view in v2 but NOT now.
2. **System-initiated changes:** Sidekiq jobs have `user_id: nil`. Display as "System" in the UI.
3. **Deleted auditable records:** `Audited::Audit` records persist after the auditable is deleted. The serializer must handle `audit.auditable` being nil (use `try(:name)` pattern).
4. **Large JSONB diffs:** `automation_rule.actions` can produce huge diffs. Cap at 10KB in frontend.
5. **Pre-install records:** Existing records before `audited` is installed have no trail. First version = 1.

---

## What NOT to do

- Do NOT copy code from `../chatwoot-upstream/enterprise/app/models/enterprise/audit_log.rb` or any enterprise directory
- Do NOT modify any existing Pundit policy files (those are for F2: Custom Roles)
- Do NOT create an `Overlay::AuditEvent` or `Overlay::AuditLog` model -- the gem's `Audited::Audit` is sufficient
- Do NOT add a CSV export feature -- that is post-cutover scope
- Do NOT track `audited` on Conversation or Message models -- too high-churn, would flood the table
- Do NOT remove `audited` auto-detection of `current_user` from devise_token_auth -- it works out of the box, just verify in tests

---

## Definition of done checklist

- [ ] `audited` gem in Gemfile, `bundle install` passes
- [ ] Migration for `audits` table runs cleanly
- [ ] All 14 models have `audited` macro with correct `only:`/`except:` config (one line each)
- [ ] `config/initializers/overlay_audited.rb` in place with `max_audits: 50`
- [ ] All 14 model spec tests pass (creation, exclusion, association, destroy, max_audits)
- [ ] `AuditLogsController` at `app/controllers/api/v1/accounts/overlay/audit_logs_controller.rb` with `index` and `show`
- [ ] `AuditLogPolicy` at `app/policies/overlay/audit_log_policy.rb` -- admin-only
- [ ] Policy spec passes (admin yes, agent no, scope filtering)
- [ ] All 10 controller spec tests pass (auth, scoping, filtering, pagination, cross-account)
- [ ] Routes added in clearly-marked overlay block
- [ ] Vue AuditLogIndex page renders in Settings with filter bar, table, pagination
- [ ] Vue diff view shows before/after correctly for JSONB fields
- [ ] Vitest frontend specs pass
- [ ] No sensitive data (passwords, tokens) appears in any audit record (verified by test #3)
- [ ] `OVERLAY.md` entry written with rationale and file inventory

---

## File inventory (all files this spec creates or modifies)

**New files:**
- `config/initializers/overlay_audited.rb`
- `app/controllers/api/v1/accounts/overlay/audit_logs_controller.rb`
- `app/policies/overlay/audit_log_policy.rb`
- `app/javascript/dashboard/components-next/overlay/audit-log/AuditLogIndex.vue`
- `app/javascript/dashboard/components-next/overlay/audit-log/AuditLogFilters.vue`
- `app/javascript/dashboard/components-next/overlay/audit-log/AuditLogTable.vue`
- `app/javascript/dashboard/components-next/overlay/audit-log/AuditLogRow.vue`
- `app/javascript/dashboard/components-next/overlay/audit-log/AuditLogDiffView.vue`
- `app/javascript/dashboard/components-next/overlay/audit-log/useAuditLogs.js`
- `app/javascript/dashboard/store-next/overlay/auditLogs.js`
- `app/javascript/dashboard/routes/dashboard/settings/overlay/auditLog.routes.js`
- `spec/overlay/models/audit_integration_spec.rb`
- `spec/overlay/policies/audit_log_policy_spec.rb`
- `spec/overlay/controllers/audit_logs_controller_spec.rb`
- `spec/overlay/frontend/audit-log/AuditLogIndex.spec.js`
- `spec/overlay/frontend/audit-log/AuditLogDiffView.spec.js`
- `spec/overlay/frontend/audit-log/useAuditLogs.spec.js`

**Modified files (one line each):**
- `Gemfile` (add `audited` gem)
- `app/models/account.rb` (add `audited` line)
- `app/models/user.rb` (add `audited` line)
- `app/models/account_user.rb` (add `audited` line)
- `app/models/inbox.rb` (add `audited` line)
- `app/models/inbox_member.rb` (add `audited` line)
- `app/models/team.rb` (add `audited` line)
- `app/models/team_member.rb` (add `audited` line)
- `app/models/macro.rb` (add `audited` line)
- `app/models/automation_rule.rb` (add `audited` line)
- `app/models/agent_bot.rb` (add `audited` line)
- `app/models/webhook.rb` (add `audited` line)
- `app/models/canned_response.rb` (add `audited` line)
- `app/models/custom_attribute_definition.rb` (add `audited` line)
- `config/routes.rb` (add overlay namespace with audit_logs routes)
- Settings sidebar config (add Audit Log entry)
- Settings routes children array (register audit log route)

**Migration files (generated):**
- `db/migrate/<timestamp>_overlay_audit_install_audited.rb`
