# Spec: Custom Roles / RBAC (Track B)

**Goal:** Extend Chatwoot's binary Agent/Admin role system with fine-grained, per-account custom roles gated via Pundit policies.

**Branch:** `feature/custom-roles` (from `community-overlay`)

**Estimated wall-clock:** 45 hours

**Risk:** HIGH -- privilege escalation bugs in Pundit policies are the #1 security risk in this entire project.

**SECURITY: Every modified policy file requires the maintainer's line-by-line review before merge. No exceptions.**

---

## What you are building

A `Overlay::CustomRole` model with a `permissions` string array. An `AccountUser` gets a nullable `custom_role_id` FK. A concern (`Overlay::RolePermissions`) adds `has_permission?` to `AccountUser`. Every existing Pundit policy gets retrofitted to check permissions instead of only checking `administrator?`. A CRUD controller for roles. A Vue settings page with a permission matrix.

**No rolify gem.** Direct FK approach: `account_users.custom_role_id -> overlay_custom_roles.id`. Simpler, fewer moving parts.

**Do NOT copy any code from `../chatwoot-upstream/enterprise/`.** Read it for reference patterns only.

---

## The permission system

### Valid permissions (exhaustive list -- 31 total)

```ruby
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
```

### Default role seeds

| Role | Permissions |
|------|------------|
| `agent` | conversation_read, conversation_write, contact_read, contact_write, canned_response_read, macro_read, knowledge_base_read |
| `admin` | ALL 31 permissions |
| `billing_only` | conversation_read, contact_read, report_read, billing_manage |
| `escalation_lead` | conversation_read, conversation_write, conversation_manage, contact_read, contact_write, contact_manage, team_read, team_manage, inbox_read, canned_response_read, canned_response_manage, macro_read, macro_manage, report_read, knowledge_base_read |
| `auditor` | conversation_read, contact_read, report_read, audit_log_read |

### Permission resolution rules

1. `administrator?` (legacy enum role=1) -> ALL permissions, always. Short-circuit, no DB lookup.
2. `agent` (role=0) + `custom_role_id` set -> use `custom_role.permissions` array.
3. `agent` (role=0) + `custom_role_id` NULL -> default agent permissions (conversation_read, conversation_write, contact_read, contact_write, canned_response_read, macro_read, knowledge_base_read).

### Full permission matrix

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

## Implementation order (TDD)

### Phase 1: Migrations

**File: `db/migrate/<timestamp>_overlay_custom_roles_create_custom_roles.rb`**

```ruby
class OverlayCustomRolesCreateCustomRoles < ActiveRecord::Migration[7.0]
  def change
    create_table :overlay_custom_roles do |t|
      t.string :name, null: false
      t.text :description
      t.string :permissions, array: true, null: false, default: []
      t.references :account, null: false, foreign_key: true
      t.timestamps
    end

    add_index :overlay_custom_roles, [:account_id, :name], unique: true
  end
end
```

**File: `db/migrate/<timestamp>_overlay_custom_roles_add_custom_role_to_account_users.rb`**

```ruby
class OverlayCustomRolesAddCustomRoleToAccountUsers < ActiveRecord::Migration[7.0]
  def change
    unless column_exists?(:account_users, :custom_role_id)
      add_column :account_users, :custom_role_id, :bigint
    end
    unless index_exists?(:account_users, :custom_role_id)
      add_index :account_users, :custom_role_id
    end
    unless foreign_key_exists?(:account_users, :overlay_custom_roles, column: :custom_role_id)
      add_foreign_key :account_users, :overlay_custom_roles, column: :custom_role_id
    end
  end
end
```

Note: the `account_users` migration is idempotent because upstream may already have `custom_role_id` column (it references their enterprise model).

### Phase 2: Model + Concern (write tests first)

**Test file: `spec/overlay/models/custom_role_spec.rb`**

| # | Test | Assertion |
|---|------|-----------|
| 1 | Valid role with valid permissions saves | `expect(role).to be_valid` |
| 2 | Role with invalid permission rejects | `expect(role.errors[:permissions]).to be_present` |
| 3 | Role name unique per account | Duplicate name in same account = validation error |
| 4 | Same role name in different accounts OK | Both save successfully |
| 5 | Destroying role nullifies account_user.custom_role_id | `expect(account_user.reload.custom_role_id).to be_nil` |
| 6 | Role with empty permissions is invalid | `errors.add` on empty array |

**Test file: `spec/overlay/models/role_permissions_spec.rb`**

| # | Test | Assertion |
|---|------|-----------|
| 1 | Administrator has_permission? always true | `expect(admin_au.has_permission?('anything')).to be true` |
| 2 | Agent without custom_role has default permissions | `expect(agent_au.has_permission?('conversation_read')).to be true` |
| 3 | Agent without custom_role lacks admin permissions | `expect(agent_au.has_permission?('account_manage')).to be false` |
| 4 | Agent with billing_only role gets billing_manage | `expect(au.has_permission?('billing_manage')).to be true` |
| 5 | Agent with billing_only role lacks conversation_write | `expect(au.has_permission?('conversation_write')).to be false` |
| 6 | has_any_permission? returns true if any match | Test with mixed valid/invalid |

**File: `app/models/overlay/custom_role.rb`**

```ruby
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
      conversation_read conversation_write conversation_manage
      contact_read contact_write contact_manage
      inbox_read inbox_manage
      team_read team_manage
      report_read report_manage
      automation_read automation_manage
      macro_read macro_manage
      canned_response_read canned_response_manage
      knowledge_base_read knowledge_base_manage
      agent_bot_read agent_bot_manage
      webhook_manage label_manage campaign_manage
      custom_attribute_manage account_manage billing_manage
      audit_log_read sla_manage role_manage
    ].freeze

    DEFAULT_AGENT_PERMISSIONS = %w[
      conversation_read conversation_write
      contact_read contact_write
      canned_response_read macro_read
      knowledge_base_read
    ].freeze

    validate :permissions_are_valid
    validate :permissions_not_empty

    private

    def permissions_are_valid
      invalid = permissions - VALID_PERMISSIONS
      errors.add(:permissions, "contain invalid values: #{invalid.join(', ')}") if invalid.any?
    end

    def permissions_not_empty
      errors.add(:permissions, 'must contain at least one permission') if permissions.empty?
    end
  end
end
```

**File: `app/models/concerns/overlay/role_permissions.rb`**

```ruby
module Overlay
  module RolePermissions
    extend ActiveSupport::Concern

    def has_permission?(permission)
      return true if administrator?

      if custom_role.present?
        custom_role.permissions.include?(permission.to_s)
      else
        Overlay::CustomRole::DEFAULT_AGENT_PERMISSIONS.include?(permission.to_s)
      end
    end

    def has_any_permission?(*permissions)
      permissions.any? { |p| has_permission?(p) }
    end
  end
end
```

**Modify: `app/models/account_user.rb`** -- add these two lines:

```ruby
include Overlay::RolePermissions
belongs_to :custom_role, class_name: 'Overlay::CustomRole', optional: true
```

**Modify: `app/models/account.rb`** -- add:

```ruby
has_many :overlay_custom_roles, class_name: 'Overlay::CustomRole', dependent: :destroy
```

### Phase 3: Pundit policy retrofit (HIGHEST RISK -- write tests first for EVERY policy)

**THE RETROFIT PATTERN:**

Every policy method transforms from:
```ruby
# BEFORE
def index?
  @account_user.administrator?
end
```
To:
```ruby
# AFTER
# SECURITY: Security maintainer must review
def index?
  @account_user.administrator? || @account_user.has_permission?('the_permission')
end
```

The `administrator?` check ALWAYS comes first (short-circuit). Never remove it. Never change the order.

**Complete list of policy files to modify (21 files):**

Write the test file FIRST for each policy, then modify the policy.

| # | Policy file | Test file | Permission(s) | What changes |
|---|-------------|-----------|---------------|-------------|
| 1 | `app/policies/account_policy.rb` | `spec/overlay/policies/account_policy_spec.rb` | `account_manage` | `update?`: add `\|\| has_permission?('account_manage')` |
| 2 | `app/policies/agent_bot_policy.rb` | `spec/overlay/policies/agent_bot_policy_spec.rb` | `agent_bot_read`, `agent_bot_manage` | Read actions: `agent_bot_read`; write actions: `agent_bot_manage` |
| 3 | `app/policies/automation_rule_policy.rb` | `spec/overlay/policies/automation_rule_policy_spec.rb` | `automation_read`, `automation_manage` | Read: `automation_read`; write: `automation_manage` |
| 4 | `app/policies/campaign_policy.rb` | `spec/overlay/policies/campaign_policy_spec.rb` | `campaign_manage` | All actions: `campaign_manage` |
| 5 | `app/policies/contact_policy.rb` | `spec/overlay/policies/contact_policy_spec.rb` | `contact_read`, `contact_write`, `contact_manage` | Read: `contact_read`; write: `contact_write`; destroy: `contact_manage` |
| 6 | `app/policies/conversation_policy.rb` | `spec/overlay/policies/conversation_policy_spec.rb` | `conversation_read`, `conversation_write`, `conversation_manage` | Read: `conversation_read` + existing assignment scoping; manage: `conversation_manage` |
| 7 | `app/policies/custom_filter_policy.rb` | NO CHANGE | -- | Personal filters, no role gating needed |
| 8 | `app/policies/hook_policy.rb` | `spec/overlay/policies/hook_policy_spec.rb` | `webhook_manage` | All actions: `webhook_manage` |
| 9 | `app/policies/inbox_policy.rb` | `spec/overlay/policies/inbox_policy_spec.rb` | `inbox_read`, `inbox_manage` | List: `inbox_read`; CRUD: `inbox_manage` |
| 10 | `app/policies/label_policy.rb` | `spec/overlay/policies/label_policy_spec.rb` | `label_manage` | All actions: `label_manage` |
| 11 | `app/policies/macro_policy.rb` | `spec/overlay/policies/macro_policy_spec.rb` | `macro_read`, `macro_manage` | Use: `macro_read`; CRUD: `macro_manage` |
| 12 | `app/policies/portal_policy.rb` | `spec/overlay/policies/portal_policy_spec.rb` | `knowledge_base_read`, `knowledge_base_manage` | View: `knowledge_base_read`; manage: `knowledge_base_manage` |
| 13 | `app/policies/report_policy.rb` | `spec/overlay/policies/report_policy_spec.rb` | `report_read`, `report_manage` | View: `report_read`; manage: `report_manage` |
| 14 | `app/policies/team_policy.rb` | `spec/overlay/policies/team_policy_spec.rb` | `team_read`, `team_manage` | List: `team_read`; manage: `team_manage` |
| 15 | `app/policies/team_member_policy.rb` | `spec/overlay/policies/team_member_policy_spec.rb` | `team_manage` | All actions: `team_manage` |
| 16 | `app/policies/user_policy.rb` | `spec/overlay/policies/user_policy_spec.rb` | `account_manage` | All actions: `account_manage` |
| 17 | `app/policies/webhook_policy.rb` | `spec/overlay/policies/webhook_policy_spec.rb` | `webhook_manage` | All actions: `webhook_manage` |
| 18 | `app/policies/article_policy.rb` | `spec/overlay/policies/article_policy_spec.rb` | `knowledge_base_manage` | Manage actions: `knowledge_base_manage` |
| 19 | `app/policies/category_policy.rb` | `spec/overlay/policies/category_policy_spec.rb` | `knowledge_base_manage` | Manage actions: `knowledge_base_manage` |
| 20 | `app/policies/assignment_policy_policy.rb` | `spec/overlay/policies/assignment_policy_policy_spec.rb` | `inbox_manage` | All actions: `inbox_manage` |
| 21 | `app/policies/csat_survey_response_policy.rb` | `spec/overlay/policies/csat_survey_response_policy_spec.rb` | `report_read` | Index: `report_read` |

**Each test file must test:**
- Admin can do the action -> true
- Agent without custom_role cannot do admin actions -> false (or true for agent-default actions like conversation_read)
- Agent with the specific permission via custom_role can do the action -> true
- Agent with a DIFFERENT permission cannot do the action -> false

**SECURITY: Mark every policy change with a comment `# SECURITY: Security maintainer must review`**

**Files NOT modified:** `app/policies/application_policy.rb` (base class), `app/policies/custom_filter_policy.rb` (personal filters).

### Phase 4: New overlay policy for CustomRole CRUD

**Test file: `spec/overlay/policies/custom_role_policy_spec.rb`**

Tests:
- Admin can index/show/create/update/destroy -> true
- Agent with role_manage permission can index/show/create/update/destroy -> true
- Agent without role_manage cannot do any CRUD -> false

**File: `app/policies/overlay/custom_role_policy.rb`**

```ruby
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

### Phase 5: Controller (write tests first)

**Test file: `spec/overlay/controllers/custom_roles_controller_spec.rb`**

| # | Test | Assertion |
|---|------|-----------|
| 1 | Admin can list roles | 200 + roles in response |
| 2 | Admin can create role with valid permissions | 201 + role created |
| 3 | Create rejects invalid permissions | 422 |
| 4 | Admin can update role | 200 + permissions changed |
| 5 | Admin can delete role without users | 204 |
| 6 | Delete role with users nullifies their custom_role_id | Role deleted, users' custom_role_id = nil |
| 7 | Agent without role_manage gets 403 | 403 response |
| 8 | Roles scoped to current account | Other account's roles not visible |

**File: `app/controllers/api/v1/accounts/overlay/custom_roles_controller.rb`**

```ruby
module Api::V1::Accounts::Overlay
  class CustomRolesController < Api::V1::Accounts::BaseController
    before_action :authorize_request
    before_action :set_custom_role, only: [:show, :update, :destroy]

    def index
      @roles = Current.account.overlay_custom_roles
      render json: { data: @roles }
    end

    def show
      render json: { data: @custom_role }
    end

    def create
      @custom_role = Current.account.overlay_custom_roles.new(custom_role_params)
      if @custom_role.save
        render json: { data: @custom_role }, status: :created
      else
        render json: { errors: @custom_role.errors }, status: :unprocessable_entity
      end
    end

    def update
      if @custom_role.update(custom_role_params)
        render json: { data: @custom_role }
      else
        render json: { errors: @custom_role.errors }, status: :unprocessable_entity
      end
    end

    def destroy
      @custom_role.destroy!
      head :no_content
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

**Modify: existing agents controller** -- add `:custom_role_id` to permitted params so admins can assign roles to agents.

### Phase 6: Default role seeds

**File: `db/seeds/overlay_custom_roles.rb`**

Create the 5 default roles (agent, admin, billing_only, escalation_lead, auditor) per the permission matrix above. Also create a rake task: `rake overlay:seed_roles`.

### Phase 7: Routes

**In `config/routes.rb`** inside accounts scope:

```ruby
# === COMMUNITY OVERLAY: Custom Roles (start) ===
namespace :overlay do
  resources :custom_roles, only: [:index, :show, :create, :update, :destroy]
end
# === COMMUNITY OVERLAY: Custom Roles (end) ===
```

### Phase 8: Security/adversarial tests (CRITICAL)

**Test file: `spec/overlay/security/privilege_escalation_spec.rb`**

| # | Test | What it verifies |
|---|------|-----------------|
| 1 | Agent cannot assign admin role to self via API | POST to agents update with administrator role -> rejected |
| 2 | Agent cannot modify their own custom_role_id via agents update endpoint | Must be admin or have role_manage |
| 3 | Custom role with all permissions behaves identically to administrator | has_permission? returns true for all 31 permissions |
| 4 | Removing a permission from a role immediately affects the user's next request | Update role -> remove permission -> next policy check fails |
| 5 | Cross-account role ID injection returns 404 | POST with custom_role_id from another account -> 404 not the other account's role |
| 6 | Last admin protection: cannot downgrade the only administrator | If only one admin, changing their role to agent -> rejected |

### Phase 9: Last admin protection

In the agents controller (or wherever role changes happen), add a check:

```ruby
def prevent_last_admin_downgrade
  return unless @agent.account_user.administrator?
  return unless params[:role] != 'administrator' || params[:custom_role_id].present?

  admin_count = Current.account.account_users.where(role: :administrator).count
  if admin_count <= 1
    render json: { error: 'Cannot remove the last administrator' }, status: :unprocessable_entity
    return
  end
end
```

### Phase 10: Frontend

**Vue component files:**

```
app/javascript/dashboard/components-next/overlay/custom-roles/
  CustomRolesIndex.vue           -- list all roles with table
  CustomRoleForm.vue             -- create/edit form with permission matrix
  PermissionMatrix.vue           -- grouped checkbox grid
  UserRoleAssignment.vue         -- dropdown on agent profile page
  useCustomRoles.js              -- composable for CRUD
```

**Pinia store:**
```
app/javascript/dashboard/store-next/overlay/customRoles.js
```

State: `{ roles: [], loading: false, selectedRole: null }`
Actions: `fetchRoles(accountId)`, `createRole(accountId, payload)`, `updateRole(accountId, id, payload)`, `deleteRole(accountId, id)`, `assignRoleToUser(accountId, userId, roleId)`

**Route:**
```javascript
// app/javascript/dashboard/routes/dashboard/settings/overlay/customRoles.routes.js
export default {
  path: 'overlay-custom-roles',
  name: 'overlay_custom_roles',
  meta: { permissions: ['administrator'] },
  component: () => import('../../../components-next/overlay/custom-roles/CustomRolesIndex.vue'),
};
```

**Settings sidebar:**
```javascript
{
  icon: 'shield-lock',
  label: 'CUSTOM_ROLES',
  toState: 'overlay_custom_roles',
  toStateName: 'overlay_custom_roles',
  showOnlyToAdmins: true,
}
```

**Permission groups in the UI matrix:**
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

**UI behavior:**
- Roles list: table with Name, Description, # Users, Permissions count, Edit/Delete actions
- Create/Edit: name field, description textarea, PermissionMatrix grouped checkboxes
- Delete confirmation modal: "X users currently have this role. They will revert to default agent permissions."
- Agent profile integration: "Custom Role" dropdown on existing agent page, triggers PATCH to agents endpoint with `custom_role_id`

**Frontend tests (Vitest):**

| File | Tests |
|------|-------|
| `spec/overlay/frontend/custom-roles/CustomRolesIndex.spec.js` | Renders role list |
| `spec/overlay/frontend/custom-roles/CustomRoleForm.spec.js` | Permission checkboxes toggle correctly |
| `spec/overlay/frontend/custom-roles/PermissionMatrix.spec.js` | All permission groups render with correct checkboxes |
| `spec/overlay/frontend/custom-roles/UserRoleAssignment.spec.js` | Dropdown shows roles, selection triggers API |

---

## Edge cases to handle

1. **Last admin protection:** Prevent the last administrator from being downgraded. Check `account_users.where(role: :administrator).count > 1` before allowing role change.
2. **Role deletion with active users:** Nullifies `custom_role_id`, reverts to default agent permissions. Show user count in delete confirmation.
3. **Permission is live:** `has_permission?` does a live DB lookup via `custom_role.permissions`. No cache to invalidate. If we add caching later, this becomes critical.
4. **SAML role mapping (future):** Keep role `name` IdP-friendly (lowercase, no spaces) for future SAML integration.
5. **Backward compatibility:** Existing agents without `custom_role_id` continue to work with default agent permissions. Admins continue to work with full permissions. Zero migration disruption.

---

## What NOT to do

- Do NOT use the `rolify` gem -- direct FK approach is simpler
- Do NOT copy from `../chatwoot-upstream/enterprise/app/models/custom_role.rb`
- Do NOT modify `application_policy.rb` (base class)
- Do NOT modify `custom_filter_policy.rb` (personal filters, no role gating)
- Do NOT remove the `administrator?` check from any policy -- it must ALWAYS be the first check (short-circuit)
- Do NOT allow an agent to change their OWN `custom_role_id` -- only admins or users with `role_manage` can assign roles
- Do NOT allow creating a role with zero permissions -- validate at least one
- Do NOT skip writing tests for any policy file -- every policy gets a test, no exceptions
- Do NOT merge without Mohan reviewing every modified policy file line-by-line

---

## Definition of done checklist

- [ ] `Overlay::CustomRole` model with validations and `VALID_PERMISSIONS` constant
- [ ] Migration for `overlay_custom_roles` table runs cleanly
- [ ] Migration for `custom_role_id` on `account_users` runs cleanly (idempotent)
- [ ] `Overlay::RolePermissions` concern included in `AccountUser`
- [ ] All 6 model spec tests pass (custom_role_spec)
- [ ] All 6 role_permissions spec tests pass
- [ ] `CustomRolesController` with full CRUD
- [ ] `CustomRolePolicy` -- admin or role_manage only
- [ ] All 21 existing policy files retrofitted with permission checks
- [ ] **SECURITY: All 21 policy files marked with "SECURITY: Security maintainer must review" comment**
- [ ] All 17+ policy spec files pass (positive + negative cases)
- [ ] All 8 controller spec tests pass
- [ ] All 6 adversarial security tests pass
- [ ] Last-admin protection tested and working
- [ ] Default role seeds created (rake task works)
- [ ] Routes in clearly-marked overlay block
- [ ] Vue CustomRolesIndex renders in Settings
- [ ] Vue PermissionMatrix renders all 11 permission groups
- [ ] Vue UserRoleAssignment dropdown works on agent profile
- [ ] Vitest frontend specs pass
- [ ] **MANDATORY: Mohan has read every modified policy file end-to-end**
- [ ] **MANDATORY: Mohan has read the privilege_escalation_spec.rb**
- [ ] `OVERLAY.md` entry with rationale, file inventory, and security notes
- [ ] Pen-test scope documented (all 21 policy files + CustomRolesController + agents update endpoint)

---

## File inventory

**New files:**
- `app/models/overlay/custom_role.rb`
- `app/models/concerns/overlay/role_permissions.rb`
- `app/controllers/api/v1/accounts/overlay/custom_roles_controller.rb`
- `app/policies/overlay/custom_role_policy.rb`
- `db/seeds/overlay_custom_roles.rb`
- `app/javascript/dashboard/components-next/overlay/custom-roles/CustomRolesIndex.vue`
- `app/javascript/dashboard/components-next/overlay/custom-roles/CustomRoleForm.vue`
- `app/javascript/dashboard/components-next/overlay/custom-roles/PermissionMatrix.vue`
- `app/javascript/dashboard/components-next/overlay/custom-roles/UserRoleAssignment.vue`
- `app/javascript/dashboard/components-next/overlay/custom-roles/useCustomRoles.js`
- `app/javascript/dashboard/store-next/overlay/customRoles.js`
- `app/javascript/dashboard/routes/dashboard/settings/overlay/customRoles.routes.js`
- `spec/overlay/models/custom_role_spec.rb`
- `spec/overlay/models/role_permissions_spec.rb`
- `spec/overlay/policies/custom_role_policy_spec.rb`
- `spec/overlay/policies/account_policy_spec.rb`
- `spec/overlay/policies/agent_bot_policy_spec.rb`
- `spec/overlay/policies/automation_rule_policy_spec.rb`
- `spec/overlay/policies/campaign_policy_spec.rb`
- `spec/overlay/policies/contact_policy_spec.rb`
- `spec/overlay/policies/conversation_policy_spec.rb`
- `spec/overlay/policies/hook_policy_spec.rb`
- `spec/overlay/policies/inbox_policy_spec.rb`
- `spec/overlay/policies/label_policy_spec.rb`
- `spec/overlay/policies/macro_policy_spec.rb`
- `spec/overlay/policies/portal_policy_spec.rb`
- `spec/overlay/policies/report_policy_spec.rb`
- `spec/overlay/policies/team_policy_spec.rb`
- `spec/overlay/policies/team_member_policy_spec.rb`
- `spec/overlay/policies/user_policy_spec.rb`
- `spec/overlay/policies/webhook_policy_spec.rb`
- `spec/overlay/policies/article_policy_spec.rb`
- `spec/overlay/policies/category_policy_spec.rb`
- `spec/overlay/policies/assignment_policy_policy_spec.rb`
- `spec/overlay/policies/csat_survey_response_policy_spec.rb`
- `spec/overlay/controllers/custom_roles_controller_spec.rb`
- `spec/overlay/security/privilege_escalation_spec.rb`
- `spec/overlay/frontend/custom-roles/CustomRolesIndex.spec.js`
- `spec/overlay/frontend/custom-roles/CustomRoleForm.spec.js`
- `spec/overlay/frontend/custom-roles/PermissionMatrix.spec.js`
- `spec/overlay/frontend/custom-roles/UserRoleAssignment.spec.js`

**Modified files:**
- `app/models/account_user.rb` (add `include Overlay::RolePermissions`, add `belongs_to :custom_role`)
- `app/models/account.rb` (add `has_many :overlay_custom_roles`)
- `app/policies/account_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/agent_bot_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/automation_rule_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/campaign_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/contact_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/conversation_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/hook_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/inbox_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/label_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/macro_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/portal_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/report_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/team_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/team_member_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/user_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/webhook_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/article_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/category_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/assignment_policy_policy.rb` -- SECURITY: Security maintainer must review
- `app/policies/csat_survey_response_policy.rb` -- SECURITY: Security maintainer must review
- `config/routes.rb` (add overlay namespace with custom_roles routes)
- Agents controller (add `:custom_role_id` to permitted params)
- Settings sidebar config
- Settings routes children array

**Migration files:**
- `db/migrate/<timestamp>_overlay_custom_roles_create_custom_roles.rb`
- `db/migrate/<timestamp>_overlay_custom_roles_add_custom_role_to_account_users.rb`
