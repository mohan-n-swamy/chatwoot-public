---
date: 2026-04-12
plan_id: F2
title: "Feature Spec: Custom RBAC via rolify + Pundit"
status: draft
track: overlay
wall_clock_hours: 45
risk_level: HIGH
dependencies:
  - "00-master-plan.md (locked)"
  - "01-audit-log.md (audit role changes)"
  - "04-testing-strategy.md (test patterns)"
  - "Gemfile: rolify gem added"
feeds_into:
  - "01-multi-agent-execution.md (Sonnet loop config)"
  - "03-pr-workflow.md (PR: feature/custom-roles)"
  - "03-sla-engine.md (role-gated SLA admin)"
  - "05-saml-sso.md (SAML role mapping)"
branch: feature/custom-roles
parent: "[[00-master-plan]]"
security_review: MANDATORY — Mohan reads every modified policy file end-to-end before merge
pen_test_scope: every Pundit policy file touched by this feature
---

# Feature Spec: Custom Roles (RBAC)

**Purpose:** Extend Chatwoot's binary Agent/Admin role system with fine-grained, per-account custom roles. Roles map to permissions. Permissions gate controller actions via Pundit policies.

**Gem:** `rolify` (`rolify/rolify`, MIT). Provides role assignment infrastructure. We use it for the role-to-user association, NOT for permission checks (those stay in Pundit).

**Reference (read-only, do NOT copy):** `../chatwoot-upstream/enterprise/app/models/custom_role.rb`, `enterprise/app/policies/`.

**SECURITY WARNING:** This is the highest-risk overlay feature. A bug in any Pundit policy = privilege escalation. Every policy file modified by this feature requires the maintainer's line-by-line review. Mandatory third-party pen-test before production cutover.

---

## 1. Data Model

### 1.1 overlay_custom_roles table

```
db/migrate/<timestamp>_overlay_custom_roles_create_custom_roles.rb

overlay_custom_roles
  id          :bigint       PK
  name        :string       NOT NULL
  description :text
  permissions :string[]     NOT NULL, default: []   -- array of permission strings
  account_id  :bigint       NOT NULL, FK → accounts
  created_at  :datetime     NOT NULL
  updated_at  :datetime     NOT NULL

Indexes:
  index_overlay_custom_roles_on_account_id            (account_id)
  index_overlay_custom_roles_on_account_id_and_name   (account_id, name) UNIQUE
```

### 1.2 AccountUser modification

Add `custom_role_id` column to `account_users` table. (Note: upstream already has this column — `custom_role_id :bigint` — but it references the enterprise `CustomRole` model. Our migration should be idempotent: add only if column does not exist.)

```
db/migrate/<timestamp>_overlay_custom_roles_add_custom_role_to_account_users.rb

-- Add column if not exists:
add_column :account_users, :custom_role_id, :bigint, if_not_exists: true
add_index :account_users, :custom_role_id, if_not_exists: true
add_foreign_key :account_users, :overlay_custom_roles, column: :custom_role_id, if_not_exists: true
```

### 1.3 Overlay::CustomRole model

```ruby
# app/models/overlay/custom_role.rb
module Overlay
  class CustomRole < ApplicationRecord
    self.table_name = 'overlay_custom_roles'

    belongs_to :account
    has_many :account_users, foreign_key: :custom_role_id, dependent: :nullify

    validates :name, presence: true, uniqueness: { scope: :account_id }
    validates :permissions, presence: true

    # Audit trail (depends on F1 landing first)
    audited only: [:name, :permissions], associated_with: :account

    VALID_PERMISSIONS = %w[
      conversation_read
      conversation_write
      conversation_manage
      contact_read
      contact_write
      contact_manage
      inbox_read
      inbox_manage
      team_read
      team_manage
      report_read
      report_manage
      automation_read
      automation_manage
      macro_read
      macro_manage
      canned_response_read
      canned_response_manage
      knowledge_base_read
      knowledge_base_manage
      agent_bot_read
      agent_bot_manage
      webhook_manage
      label_manage
      campaign_manage
      custom_attribute_manage
      account_manage
      billing_manage
      audit_log_read
      sla_manage
      role_manage
    ].freeze

    validate :permissions_are_valid

    private

    def permissions_are_valid
      invalid = permissions - VALID_PERMISSIONS
      errors.add(:permissions, "contain invalid values: #{invalid.join(', ')}") if invalid.any?
    end
  end
end
```

---

## 2. Default Role Seeds

```ruby
# db/seeds/overlay_custom_roles.rb
# Called during setup or via rake task: rake overlay:seed_roles

DEFAULT_ROLES = [
  {
    name: 'agent',
    description: 'Standard agent. Can view and respond to assigned conversations.',
    permissions: %w[
      conversation_read conversation_write
      contact_read contact_write
      canned_response_read macro_read
      knowledge_base_read
    ]
  },
  {
    name: 'admin',
    description: 'Full account administrator. All permissions.',
    permissions: Overlay::CustomRole::VALID_PERMISSIONS
  },
  {
    name: 'billing_only',
    description: 'Read-only access plus billing management.',
    permissions: %w[
      conversation_read contact_read report_read
      billing_manage
    ]
  },
  {
    name: 'escalation_lead',
    description: 'Full agent permissions plus team management and cross-team assignment.',
    permissions: %w[
      conversation_read conversation_write conversation_manage
      contact_read contact_write contact_manage
      team_read team_manage
      inbox_read
      canned_response_read canned_response_manage
      macro_read macro_manage
      report_read
      knowledge_base_read
    ]
  },
  {
    name: 'auditor',
    description: 'Read-only access to conversations, reports, and audit log.',
    permissions: %w[
      conversation_read
      contact_read
      report_read
      audit_log_read
    ]
  }
].freeze
```

---

## 3. Permission Resolution

### 3.1 The permission check method

Add to `AccountUser`:

```ruby
# app/models/concerns/overlay/role_permissions.rb
module Overlay
  module RolePermissions
    extend ActiveSupport::Concern

    def has_permission?(permission)
      # Admin role (legacy enum) always has all permissions
      return true if administrator?

      # Custom role check
      return false unless custom_role.present?

      custom_role.permissions.include?(permission.to_s)
    end

    def has_any_permission?(*permissions)
      permissions.any? { |p| has_permission?(p) }
    end
  end
end
```

Include in `AccountUser`:

```ruby
# In app/models/account_user.rb, add:
include Overlay::RolePermissions
```

### 3.2 How legacy roles map

| Legacy `role` enum | Effective permissions |
|--------------------|---------------------|
| `administrator` (1) | ALL permissions — `has_permission?` returns `true` unconditionally |
| `agent` (0) + no custom_role | Default agent permissions (conversation_read, conversation_write, contact_read, contact_write, canned_response_read, macro_read, knowledge_base_read) |
| `agent` (0) + custom_role set | Custom role's permissions array |

**Backward compatibility:** Existing agent/admin users without a `custom_role_id` continue to work exactly as before. The permission check falls through to the legacy `administrator?` / default-agent behavior.

---

## 4. Pundit Policy Modifications

### 4.1 Complete list of upstream policy files to modify

Grepped from `../chatwoot-upstream/app/policies/`. Every file below needs the permission-check retrofit.

| # | Policy file | Current auth logic | New permission check | Permission(s) required |
|---|-------------|-------------------|---------------------|----------------------|
| 1 | `app/policies/account_policy.rb` | `@account_user.administrator?` for update | `has_permission?('account_manage')` | `account_manage` |
| 2 | `app/policies/agent_bot_policy.rb` | `@account_user.administrator?` | `has_permission?('agent_bot_manage')` for write, `has_permission?('agent_bot_read')` for read | `agent_bot_read`, `agent_bot_manage` |
| 3 | `app/policies/automation_rule_policy.rb` | `@account_user.administrator?` | `has_permission?('automation_manage')` for write, `has_permission?('automation_read')` for read | `automation_read`, `automation_manage` |
| 4 | `app/policies/campaign_policy.rb` | `@account_user.administrator?` | `has_permission?('campaign_manage')` | `campaign_manage` |
| 5 | `app/policies/contact_policy.rb` | varies (agents can read) | `has_permission?('contact_read')` for read, `has_permission?('contact_write')` for write, `has_permission?('contact_manage')` for destroy | `contact_read`, `contact_write`, `contact_manage` |
| 6 | `app/policies/conversation_policy.rb` | agents can read/write own | `has_permission?('conversation_read')` + existing assignment scoping, `has_permission?('conversation_manage')` for admin actions | `conversation_read`, `conversation_write`, `conversation_manage` |
| 7 | `app/policies/custom_filter_policy.rb` | any authenticated user | No change (personal filters) | — |
| 8 | `app/policies/hook_policy.rb` | `@account_user.administrator?` | `has_permission?('webhook_manage')` | `webhook_manage` |
| 9 | `app/policies/inbox_policy.rb` | admin for manage, agent for assigned inboxes | `has_permission?('inbox_manage')` for admin ops, `has_permission?('inbox_read')` for listing | `inbox_read`, `inbox_manage` |
| 10 | `app/policies/label_policy.rb` | `@account_user.administrator?` | `has_permission?('label_manage')` | `label_manage` |
| 11 | `app/policies/macro_policy.rb` | agents can use, admin can manage | `has_permission?('macro_read')` for use, `has_permission?('macro_manage')` for CRUD | `macro_read`, `macro_manage` |
| 12 | `app/policies/portal_policy.rb` | `@account_user.administrator?` | `has_permission?('knowledge_base_manage')` for manage, `has_permission?('knowledge_base_read')` for read | `knowledge_base_read`, `knowledge_base_manage` |
| 13 | `app/policies/report_policy.rb` | `@account_user.administrator?` | `has_permission?('report_read')` for read, `has_permission?('report_manage')` for manage | `report_read`, `report_manage` |
| 14 | `app/policies/team_policy.rb` | admin for manage | `has_permission?('team_manage')` for manage, `has_permission?('team_read')` for list | `team_read`, `team_manage` |
| 15 | `app/policies/team_member_policy.rb` | `@account_user.administrator?` | `has_permission?('team_manage')` | `team_manage` |
| 16 | `app/policies/user_policy.rb` | admin-only | `has_permission?('account_manage')` | `account_manage` |
| 17 | `app/policies/webhook_policy.rb` | `@account_user.administrator?` | `has_permission?('webhook_manage')` | `webhook_manage` |
| 18 | `app/policies/article_policy.rb` | admin for manage | `has_permission?('knowledge_base_manage')` | `knowledge_base_manage` |
| 19 | `app/policies/category_policy.rb` | admin for manage | `has_permission?('knowledge_base_manage')` | `knowledge_base_manage` |
| 20 | `app/policies/assignment_policy_policy.rb` | `@account_user.administrator?` | `has_permission?('inbox_manage')` | `inbox_manage` |
| 21 | `app/policies/csat_survey_response_policy.rb` | admin for index | `has_permission?('report_read')` | `report_read` |

**Files NOT modified:** `application_policy.rb` (base class — leave generic), `custom_filter_policy.rb` (personal, no role gating).

### 4.2 Retrofit pattern

Each policy method transforms from:

```ruby
# BEFORE
def index?
  @account_user.administrator?
end
```

To:

```ruby
# AFTER
def index?
  @account_user.administrator? || @account_user.has_permission?('the_permission')
end
```

The `administrator?` check ALWAYS comes first as a short-circuit. This ensures:
1. Legacy admin users continue to work even if no custom role is assigned
2. Performance: no DB lookup for admins
3. Safety: admins can never lock themselves out

### 4.3 New overlay policies

```ruby
# app/policies/overlay/custom_role_policy.rb
module Overlay
  class CustomRolePolicy < ApplicationPolicy
    def index?
      @account_user.administrator? || @account_user.has_permission?('role_manage')
    end

    def show?
      index?
    end

    def create?
      @account_user.administrator? || @account_user.has_permission?('role_manage')
    end

    def update?
      create?
    end

    def destroy?
      create?
    end
  end
end
```

---

## 5. Permission Matrix

Full matrix showing which permissions each default role has.

| Permission | agent | admin | billing_only | escalation_lead | auditor |
|------------|:-----:|:-----:|:------------:|:---------------:|:-------:|
| conversation_read | Y | Y | Y | Y | Y |
| conversation_write | Y | Y | - | Y | - |
| conversation_manage | - | Y | - | Y | - |
| contact_read | Y | Y | Y | Y | Y |
| contact_write | Y | Y | - | Y | - |
| contact_manage | - | Y | - | Y | - |
| inbox_read | - | Y | - | Y | - |
| inbox_manage | - | Y | - | - | - |
| team_read | - | Y | - | Y | - |
| team_manage | - | Y | - | Y | - |
| report_read | - | Y | Y | Y | Y |
| report_manage | - | Y | - | - | - |
| automation_read | - | Y | - | - | - |
| automation_manage | - | Y | - | - | - |
| macro_read | Y | Y | - | Y | - |
| macro_manage | - | Y | - | Y | - |
| canned_response_read | Y | Y | - | Y | - |
| canned_response_manage | - | Y | - | Y | - |
| knowledge_base_read | Y | Y | - | Y | - |
| knowledge_base_manage | - | Y | - | - | - |
| agent_bot_read | - | Y | - | - | - |
| agent_bot_manage | - | Y | - | - | - |
| webhook_manage | - | Y | - | - | - |
| label_manage | - | Y | - | - | - |
| campaign_manage | - | Y | - | - | - |
| custom_attribute_manage | - | Y | - | - | - |
| account_manage | - | Y | - | - | - |
| billing_manage | - | Y | Y | - | - |
| audit_log_read | - | Y | - | - | Y |
| sla_manage | - | Y | - | - | - |
| role_manage | - | Y | - | - | - |

---

## 6. Controller

### 6.1 CustomRolesController

```ruby
# app/controllers/api/v1/accounts/overlay/custom_roles_controller.rb
module Api::V1::Accounts::Overlay
  class CustomRolesController < Api::V1::Accounts::BaseController
    before_action :authorize_request
    before_action :set_custom_role, only: [:show, :update, :destroy]

    def index
      # GET /api/v1/accounts/:account_id/overlay/custom_roles
      # Returns all custom roles for the account
    end

    def show
      # GET /api/v1/accounts/:account_id/overlay/custom_roles/:id
    end

    def create
      # POST /api/v1/accounts/:account_id/overlay/custom_roles
      # Params: { name:, description:, permissions: [] }
    end

    def update
      # PATCH /api/v1/accounts/:account_id/overlay/custom_roles/:id
      # Params: { name:, description:, permissions: [] }
    end

    def destroy
      # DELETE /api/v1/accounts/:account_id/overlay/custom_roles/:id
      # Fails if any account_users still reference this role
    end

    private

    def authorize_request
      authorize Overlay::CustomRole
    end

    def set_custom_role
      @custom_role = Current.account.overlay_custom_roles.find(params[:id])
    end

    def custom_role_params
      params.require(:custom_role).permit(:name, :description, permissions: [])
    end
  end
end
```

### 6.2 Account association

Add to `Account` model:

```ruby
# In app/models/account.rb
has_many :overlay_custom_roles, class_name: 'Overlay::CustomRole', dependent: :destroy
```

### 6.3 AccountUser association

Add to `AccountUser` model:

```ruby
# In app/models/account_user.rb
belongs_to :custom_role, class_name: 'Overlay::CustomRole', optional: true
```

### 6.4 Agents/users controller modification

Modify `Api::V1::Accounts::AgentsController` to accept `custom_role_id` in the update params, so admins can assign roles to agents:

```ruby
# In existing agents_controller.rb, add :custom_role_id to permitted params
def agent_params
  # existing params + :custom_role_id
end
```

---

## 7. Routes

```ruby
# config/routes.rb — inside accounts scope
# === COMMUNITY OVERLAY: Custom Roles (start) ===
namespace :overlay do
  resources :custom_roles, only: [:index, :show, :create, :update, :destroy]
end
# === COMMUNITY OVERLAY: Custom Roles (end) ===
```

---

## 8. Frontend

### 8.1 Component tree

```
app/javascript/dashboard/components-next/overlay/custom-roles/
  CustomRolesIndex.vue           -- list all roles for the account
  CustomRoleForm.vue             -- create/edit role form
  PermissionMatrix.vue           -- checkbox grid of all permissions
  UserRoleAssignment.vue         -- dropdown on user profile to assign role
  useCustomRoles.js              -- composable: CRUD operations
```

### 8.2 Pinia store

```
app/javascript/dashboard/store-next/overlay/customRoles.js
```

State: `{ roles: [], loading: false, selectedRole: null }`
Actions: `fetchRoles(accountId)`, `createRole(accountId, payload)`, `updateRole(accountId, id, payload)`, `deleteRole(accountId, id)`, `assignRoleToUser(accountId, userId, roleId)`
Getters: `roleById(id)`, `roleNames`

### 8.3 Route registration

```javascript
// app/javascript/dashboard/routes/dashboard/settings/overlay/customRoles.routes.js
export default {
  path: 'overlay-custom-roles',
  name: 'overlay_custom_roles',
  meta: { permissions: ['administrator'] },
  component: () => import('../../../components-next/overlay/custom-roles/CustomRolesIndex.vue'),
};
```

### 8.4 Settings sidebar entry

```javascript
{
  icon: 'shield-lock',
  label: 'CUSTOM_ROLES',
  toState: 'overlay_custom_roles',
  toStateName: 'overlay_custom_roles',
  showOnlyToAdmins: true,
}
```

### 8.5 UI behavior

- **Roles list:** Table with Name, Description, # Users, Permissions count, Actions (edit/delete)
- **Create/Edit form:** Name field, Description textarea, PermissionMatrix component (grouped checkboxes: Conversations, Contacts, Inboxes, Teams, Reports, Automation, Knowledge Base, Admin)
- **Delete confirmation:** Modal with "X users currently have this role. They will revert to default agent permissions."
- **User profile integration:** On the agent profile page (existing), add a "Custom Role" dropdown that lists available roles. Selecting one POSTs to the agents update endpoint with `custom_role_id`.
- **Permission groups in the matrix UI:**
  - Conversations: read, write, manage
  - Contacts: read, write, manage
  - Inboxes: read, manage
  - Teams: read, manage
  - Reports: read, manage
  - Automation: read, manage
  - Macros: read, manage
  - Canned Responses: read, manage
  - Knowledge Base: read, manage
  - Agent Bots: read, manage
  - Admin: account_manage, billing_manage, role_manage, audit_log_read, sla_manage, webhook_manage, label_manage, campaign_manage, custom_attribute_manage

---

## 9. Test Matrix

### 9.1 Model specs

| Test file | Test description | Assertion |
|-----------|-----------------|-----------|
| `spec/overlay/models/custom_role_spec.rb` | Valid role with valid permissions saves | `expect(role).to be_valid` |
| same file | Role with invalid permission rejects | `expect(role.errors[:permissions]).to be_present` |
| same file | Role name unique per account | Duplicate name in same account = validation error |
| same file | Same role name in different accounts OK | Both save successfully |
| same file | Destroying role nullifies account_user.custom_role_id | `expect(account_user.reload.custom_role_id).to be_nil` |
| `spec/overlay/models/role_permissions_spec.rb` | Administrator has_permission? always true | `expect(admin_au.has_permission?('anything')).to be true` |
| same file | Agent without custom_role has default permissions | `expect(agent_au.has_permission?('conversation_read')).to be true` |
| same file | Agent without custom_role lacks admin permissions | `expect(agent_au.has_permission?('account_manage')).to be false` |
| same file | Agent with custom_role gets role permissions | Assign billing_only role, verify billing_manage = true, conversation_write = false |
| same file | has_any_permission? returns true if any match | Test with mixed valid/invalid permissions |

### 9.2 Policy specs (CRITICAL — one per policy file)

| Test file | Tests |
|-----------|-------|
| `spec/overlay/policies/account_policy_spec.rb` | Admin can update; agent cannot; billing_only cannot; role with account_manage can |
| `spec/overlay/policies/agent_bot_policy_spec.rb` | Admin can CRUD; agent cannot; role with agent_bot_manage can; role with agent_bot_read can only index/show |
| `spec/overlay/policies/automation_rule_policy_spec.rb` | Admin can CRUD; role with automation_manage can; automation_read can only index/show |
| `spec/overlay/policies/campaign_policy_spec.rb` | Admin can manage; role with campaign_manage can |
| `spec/overlay/policies/contact_policy_spec.rb` | Agent can read+write; role with contact_manage can destroy; auditor can only read |
| `spec/overlay/policies/conversation_policy_spec.rb` | Agent can read+write assigned; escalation_lead can manage all; auditor can only read |
| `spec/overlay/policies/hook_policy_spec.rb` | Admin can manage; role with webhook_manage can |
| `spec/overlay/policies/inbox_policy_spec.rb` | Admin can manage; role with inbox_read can list; role with inbox_manage can CRUD |
| `spec/overlay/policies/label_policy_spec.rb` | Admin can manage; role with label_manage can |
| `spec/overlay/policies/macro_policy_spec.rb` | Agent can use (macro_read); admin can manage; role with macro_manage can CRUD |
| `spec/overlay/policies/portal_policy_spec.rb` | Admin can manage; role with knowledge_base_read can view; knowledge_base_manage can edit |
| `spec/overlay/policies/report_policy_spec.rb` | Admin can view; role with report_read can; role with report_manage can manage |
| `spec/overlay/policies/team_policy_spec.rb` | Admin can manage; role with team_manage can; team_read can list |
| `spec/overlay/policies/team_member_policy_spec.rb` | Admin can manage; role with team_manage can |
| `spec/overlay/policies/user_policy_spec.rb` | Admin can manage; role with account_manage can |
| `spec/overlay/policies/webhook_policy_spec.rb` | Admin can manage; role with webhook_manage can |
| `spec/overlay/policies/custom_role_policy_spec.rb` | Admin can CRUD; role with role_manage can CRUD; agent cannot |

### 9.3 Controller specs

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/controllers/custom_roles_controller_spec.rb` | Admin can list roles |
| same file | Admin can create role with valid permissions |
| same file | Create rejects invalid permissions |
| same file | Admin can update role |
| same file | Admin can delete role without users |
| same file | Delete role with users nullifies their custom_role_id |
| same file | Agent without role_manage permission gets 403 |
| same file | Roles are scoped to current account |

### 9.4 Security-specific tests (adversarial)

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/security/privilege_escalation_spec.rb` | Agent cannot assign admin role to self via API |
| same file | Agent with role_manage cannot create role with account_manage permission (DEBATABLE — discuss with Mohan) |
| same file | Agent cannot modify their own custom_role_id via agents update endpoint |
| same file | Custom role with all permissions behaves identically to administrator |
| same file | Removing a permission from a role immediately affects the user's next request |
| same file | Cross-account role ID injection returns 404, not the other account's role |

### 9.5 Frontend specs (Vitest)

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/frontend/custom-roles/CustomRolesIndex.spec.js` | Renders role list |
| `spec/overlay/frontend/custom-roles/CustomRoleForm.spec.js` | Permission checkboxes toggle correctly |
| `spec/overlay/frontend/custom-roles/PermissionMatrix.spec.js` | All permission groups render with correct checkboxes |
| `spec/overlay/frontend/custom-roles/UserRoleAssignment.spec.js` | Dropdown shows available roles, selection triggers API call |

---

## 10. Edge Cases

1. **Last admin protection:** If an admin changes their own role to a non-admin custom role, they could lock themselves out. The controller must prevent the last administrator from being downgraded. Check: `account.account_users.where(role: :administrator).count > 1` before allowing role change on an admin.
2. **Role deletion with active users:** Deleting a role that's assigned to users nullifies their `custom_role_id`, reverting them to default agent permissions. Show warning in UI with user count.
3. **Permission cache invalidation:** After a role's permissions are updated, all users with that role must have their effective permissions updated on the next request. Since `has_permission?` is a live DB lookup (via `custom_role.permissions`), no cache invalidation needed. But if we add caching later, this becomes critical.
4. **SAML role mapping (future):** When SAML SSO lands (F5), the IdP may send a role attribute. The SAML callback should look up the custom role by name and assign it. Design the role `name` field to be IdP-friendly (lowercase, no spaces).
5. **Rolify gem:** We are NOT using rolify's built-in role-checking methods (`has_role?`, `add_role`). We use rolify only for the `Role` model infrastructure and the `roles` association. All permission logic goes through our own `has_permission?` method on `AccountUser`. This keeps the permission source of truth in one place (the `Overlay::CustomRole.permissions` array) rather than spread across rolify's `roles_users` join table. UPDATE: Actually, we may not need rolify at all — the `Overlay::CustomRole` model + `custom_role_id` FK on `AccountUser` is simpler than rolify's polymorphic role infrastructure. Decision: skip rolify, use the direct FK approach. Simpler, fewer moving parts, easier to reason about in policy specs.

---

## 11. Upstream Rebase Impact Assessment

**Risk: MEDIUM-HIGH.**

- **Policy files are high-churn upstream.** Every Chatwoot release may modify policy files. Our changes add `|| has_permission?(...)` clauses. Rebase conflicts will occur when upstream modifies the same methods.
- **Mitigation:** Keep the retrofit pattern minimal (one `||` clause per method). Use a consistent pattern so conflicts are mechanical to resolve. The `administrator?` short-circuit always comes first.
- **AccountUser model is also high-churn.** Adding `include Overlay::RolePermissions` and `belongs_to :custom_role` are single lines, but the model itself changes frequently upstream.
- **Route additions** are in a clearly-marked block — low conflict risk.
- **Vue components** are in `components-next/overlay/` — no conflict.

**Rebase action:** After rebase, run the full policy spec suite. Any new policy methods added by upstream need the permission retrofit. Grep for `administrator?` in policy files to find unprotected methods.

---

## 12. Security Considerations

1. **Privilege escalation is the #1 risk.** Every Pundit policy method must be covered by a spec that tests both positive (role has permission) and negative (role lacks permission) cases.
2. **Self-role-assignment prevention:** The agents update endpoint must not allow a user to set their own `custom_role_id` to a role with higher permissions than they currently have. Only admins or users with `role_manage` can assign roles.
3. **Permission validation server-side:** The `CustomRole` model validates that `permissions` only contains values from `VALID_PERMISSIONS`. Client-side validation is cosmetic only.
4. **No role with empty permissions:** A role with `permissions: []` would have no access to anything. The model should require at least one permission.
5. **Audit trail:** Every role change and role assignment change is audited (depends on F1). The audit log captures who changed what role and when.
6. **Pen-test scope:** All 21 policy files listed in section 4.1, the CustomRolesController, the agents update endpoint (for role assignment), and the privilege escalation test suite.

---

## 13. Definition of Done

- [ ] `Overlay::CustomRole` model with validations and `VALID_PERMISSIONS` constant
- [ ] Migration for `overlay_custom_roles` table
- [ ] Migration for `custom_role_id` on `account_users` (idempotent)
- [ ] `Overlay::RolePermissions` concern included in `AccountUser`
- [ ] `CustomRolesController` with CRUD actions
- [ ] `CustomRolePolicy` — admin or role_manage only
- [ ] All 21 existing policy files retrofitted with permission checks (section 4.1)
- [ ] Default role seeds created
- [ ] Routes added in clearly-marked overlay block
- [ ] All model specs pass (validation, uniqueness, destroy cascade)
- [ ] All 17 policy spec files pass (positive + negative cases for each role)
- [ ] All controller specs pass (CRUD, auth, scoping)
- [ ] All 6 security/adversarial tests pass (privilege escalation, self-assignment, cross-account)
- [ ] Last-admin protection tested and working
- [ ] Vue CustomRolesIndex page renders in Settings
- [ ] Vue PermissionMatrix renders all permission groups
- [ ] Vue UserRoleAssignment dropdown works on agent profile
- [ ] Vitest frontend specs pass
- [ ] **MANDATORY: Mohan has read every modified policy file end-to-end**
- [ ] **MANDATORY: Mohan has read the privilege escalation test file**
- [ ] `OVERLAY.md` entry written with rationale, file inventory, and security notes
- [ ] Pen-test scope documented for pre-cutover audit
