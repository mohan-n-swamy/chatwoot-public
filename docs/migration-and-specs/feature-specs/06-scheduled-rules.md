---
date: 2026-04-12
plan_id: F6
title: "Feature Spec: Scheduled Rules (Time-Based Automation)"
status: draft
track: overlay
wall_clock_hours: 35
risk_level: medium
dependencies:
  - "00-master-plan.md (locked)"
  - "01-audit-log.md (audit rule changes)"
  - "02-custom-roles.md (automation_manage permission)"
  - "04-testing-strategy.md (test patterns)"
  - "Gemfile: sidekiq-cron gem (already added for F3)"
conditional: true
conditional_gate: "Freshdesk Supervisor rule count audit — build only if >30 load-bearing rules"
feeds_into:
  - "01-multi-agent-execution.md (Sonnet loop config)"
  - "03-pr-workflow.md (PR: feature/scheduled-rules)"
branch: feature/scheduled-rules
parent: "[[00-master-plan]]"
---

# Feature Spec: Scheduled Rules (Time-Based Automation)

**Purpose:** Replace Freshdesk's "Supervisor" automation rules — time-based rules that scan conversations periodically and apply actions. Chatwoot's built-in automation rules are event-based only (`conversation_created`, `conversation_updated`, `message_created`). This feature fills the gap: "if a conversation has been open for 48 hours with no response, add label and notify."

**Conditional build:** Only built if the Freshdesk Supervisor rule audit (Week 0 pre-flight item) shows >30 load-bearing rules. If <= 30, these can be handled by manual label workflows or Chatwoot's existing automation + webhooks.

**No additional gems needed.** Uses `sidekiq-cron` (already added for F3 SLA engine).

**Reference:** No direct upstream equivalent. Chatwoot's community `AutomationRule` model is event-based. Freshdesk Supervisor documentation is the design reference.

---

## 1. Data Model

### 1.1 overlay_scheduled_rules table

```
db/migrate/<timestamp>_overlay_scheduled_create_scheduled_rules.rb

overlay_scheduled_rules
  id                      :bigint       PK
  name                    :string       NOT NULL
  description             :text
  conditions              :jsonb        NOT NULL, default []  -- array of condition objects
  actions                 :jsonb        NOT NULL, default []  -- array of action objects
  check_interval_minutes  :integer      NOT NULL, default 15  -- how often to evaluate
  enabled                 :boolean      NOT NULL, default true
  last_evaluated_at       :datetime                           -- when job last ran this rule
  last_match_count        :integer      default 0             -- conversations matched last run
  account_id              :bigint       NOT NULL, FK → accounts
  created_at              :datetime     NOT NULL
  updated_at              :datetime     NOT NULL

Indexes:
  index_overlay_scheduled_rules_on_account_id             (account_id)
  index_overlay_scheduled_rules_on_account_id_and_enabled (account_id, enabled)
```

### 1.2 overlay_scheduled_rule_executions table (execution log)

```
db/migrate/<timestamp>_overlay_scheduled_create_rule_executions.rb

overlay_scheduled_rule_executions
  id                  :bigint       PK
  scheduled_rule_id   :bigint       NOT NULL, FK → overlay_scheduled_rules
  conversations_matched :integer    NOT NULL, default 0
  conversations_acted   :integer    NOT NULL, default 0
  errors              :jsonb        default []  -- any errors during execution
  started_at          :datetime     NOT NULL
  finished_at         :datetime
  account_id          :bigint       NOT NULL, FK → accounts
  created_at          :datetime     NOT NULL

Indexes:
  index_overlay_sre_on_scheduled_rule_id  (scheduled_rule_id)
  index_overlay_sre_on_account_id         (account_id)
  index_overlay_sre_on_created_at         (created_at)
```

---

## 2. Condition and Action Schema

### 2.1 Condition format

```json
{
  "conditions": [
    {
      "field": "status",
      "operator": "equal_to",
      "value": "open"
    },
    {
      "field": "last_activity_at",
      "operator": "older_than",
      "value": "48",
      "unit": "hours"
    },
    {
      "field": "assignee_id",
      "operator": "is_present",
      "value": null
    }
  ]
}
```

### 2.2 Supported condition fields

| Field | Type | Operators | Description |
|-------|------|-----------|-------------|
| `status` | enum | `equal_to`, `not_equal_to` | Conversation status: open, resolved, pending, snoozed |
| `priority` | enum | `equal_to`, `not_equal_to`, `is_present`, `is_not_present` | low, medium, high, urgent |
| `assignee_id` | integer | `equal_to`, `not_equal_to`, `is_present`, `is_not_present` | Agent ID |
| `team_id` | integer | `equal_to`, `not_equal_to`, `is_present`, `is_not_present` | Team ID |
| `inbox_id` | integer | `equal_to`, `not_equal_to` | Inbox ID |
| `label` | string | `contains`, `not_contains` | Label/tag name |
| `created_at` | datetime | `older_than`, `newer_than` | Conversation creation time |
| `last_activity_at` | datetime | `older_than`, `newer_than` | Last message or status change |
| `first_reply_created_at` | datetime | `is_present`, `is_not_present`, `older_than`, `newer_than` | First agent response |
| `waiting_since` | datetime | `is_present`, `is_not_present`, `older_than` | Waiting for response since |
| `snoozed_until` | datetime | `older_than`, `newer_than` | Snooze expiration |
| `custom_attributes.KEY` | any | `equal_to`, `not_equal_to`, `is_present`, `is_not_present` | Custom attribute lookup |

### 2.3 Time operators

For `older_than` and `newer_than`, the value + unit pair is converted to a time threshold:

```ruby
def threshold_time(condition)
  value = condition['value'].to_i
  unit = condition['unit'] || 'hours'

  case unit
  when 'minutes' then value.minutes.ago
  when 'hours'   then value.hours.ago
  when 'days'    then value.days.ago
  when 'weeks'   then value.weeks.ago
  else value.hours.ago
  end
end
```

### 2.4 Action format

```json
{
  "actions": [
    {
      "action_type": "assign_team",
      "value": "5"
    },
    {
      "action_type": "add_label",
      "value": "stale"
    },
    {
      "action_type": "send_notification",
      "value": {
        "type": "webhook",
        "url": "https://hooks.slack.com/...",
        "message": "Conversation #{{display_id}} has been stale for 48h"
      }
    }
  ]
}
```

### 2.5 Supported action types

| Action type | Value | Description |
|-------------|-------|-------------|
| `assign_team` | team_id (string) | Assign conversation to a team |
| `assign_agent` | agent_id (string) | Assign conversation to a specific agent |
| `unassign_agent` | null | Remove agent assignment |
| `add_label` | label name (string) | Add a label to the conversation |
| `remove_label` | label name (string) | Remove a label from the conversation |
| `change_status` | status string | Change conversation status (open, resolved, pending, snoozed) |
| `change_priority` | priority string | Change conversation priority (low, medium, high, urgent) |
| `send_notification` | `{ type, url?, message, recipients? }` | Send webhook, email, or in-app notification |
| `add_note` | note text (string) | Add an internal note to the conversation |
| `send_webhook` | `{ url, payload_template? }` | Fire a webhook with conversation data |

---

## 3. Models

### 3.1 Overlay::ScheduledRule

```ruby
# app/models/overlay/scheduled_rule.rb
module Overlay
  class ScheduledRule < ApplicationRecord
    self.table_name = 'overlay_scheduled_rules'

    belongs_to :account
    has_many :scheduled_rule_executions, class_name: 'Overlay::ScheduledRuleExecution', dependent: :destroy

    validates :name, presence: true, uniqueness: { scope: :account_id }
    validates :conditions, presence: true
    validates :actions, presence: true
    validates :check_interval_minutes, presence: true,
              numericality: { greater_than_or_equal_to: 5, less_than_or_equal_to: 1440 }

    validate :conditions_format
    validate :actions_format

    audited only: [:name, :conditions, :actions, :check_interval_minutes, :enabled],
           associated_with: :account

    scope :active, -> { where(enabled: true) }
    scope :due_for_evaluation, lambda {
      active.where(
        'last_evaluated_at IS NULL OR last_evaluated_at < NOW() - (check_interval_minutes || \' minutes\')::interval'
      )
    }

    VALID_FIELDS = %w[
      status priority assignee_id team_id inbox_id label
      created_at last_activity_at first_reply_created_at
      waiting_since snoozed_until
    ].freeze

    VALID_OPERATORS = %w[
      equal_to not_equal_to is_present is_not_present
      contains not_contains older_than newer_than
    ].freeze

    VALID_ACTIONS = %w[
      assign_team assign_agent unassign_agent
      add_label remove_label
      change_status change_priority
      send_notification add_note send_webhook
    ].freeze

    private

    def conditions_format
      return if conditions.blank?

      unless conditions.is_a?(Array) && conditions.all? { |c| c.is_a?(Hash) }
        errors.add(:conditions, 'must be an array of condition objects')
        return
      end

      conditions.each_with_index do |cond, i|
        unless cond['field'].present?
          errors.add(:conditions, "condition #{i}: field is required")
        end
        unless VALID_OPERATORS.include?(cond['operator'])
          errors.add(:conditions, "condition #{i}: invalid operator '#{cond['operator']}'")
        end
        # Allow custom_attributes.* fields
        field = cond['field']
        unless VALID_FIELDS.include?(field) || field&.start_with?('custom_attributes.')
          errors.add(:conditions, "condition #{i}: invalid field '#{field}'")
        end
      end
    end

    def actions_format
      return if actions.blank?

      unless actions.is_a?(Array) && actions.all? { |a| a.is_a?(Hash) }
        errors.add(:actions, 'must be an array of action objects')
        return
      end

      actions.each_with_index do |act, i|
        unless VALID_ACTIONS.include?(act['action_type'])
          errors.add(:actions, "action #{i}: invalid action_type '#{act['action_type']}'")
        end
      end
    end
  end
end
```

### 3.2 Overlay::ScheduledRuleExecution

```ruby
# app/models/overlay/scheduled_rule_execution.rb
module Overlay
  class ScheduledRuleExecution < ApplicationRecord
    self.table_name = 'overlay_scheduled_rule_executions'

    belongs_to :scheduled_rule, class_name: 'Overlay::ScheduledRule'
    belongs_to :account
  end
end
```

---

## 4. Service Layer

### 4.1 ScheduledRules::EvaluateService

```ruby
# app/services/overlay/scheduled_rules/evaluate_service.rb
module Overlay
  module ScheduledRules
    class EvaluateService
      # Called by the cron job. Walks all enabled rules that are due,
      # evaluates conditions, applies actions.

      def perform
        Overlay::ScheduledRule.due_for_evaluation.find_each do |rule|
          evaluate_rule(rule)
        rescue StandardError => e
          Rails.logger.error("ScheduledRule #{rule.id} evaluation failed: #{e.message}")
        end
      end

      private

      def evaluate_rule(rule)
        execution = rule.scheduled_rule_executions.create!(
          account: rule.account,
          started_at: Time.current
        )

        matching = find_matching_conversations(rule)
        acted = apply_actions(rule, matching, execution)

        execution.update!(
          conversations_matched: matching.count,
          conversations_acted: acted,
          finished_at: Time.current
        )

        rule.update!(
          last_evaluated_at: Time.current,
          last_match_count: matching.count
        )
      end

      def find_matching_conversations(rule)
        scope = Conversation.where(account_id: rule.account_id)

        rule.conditions.each do |condition|
          scope = apply_condition(scope, condition)
        end

        scope
      end

      def apply_condition(scope, condition)
        field = condition['field']
        operator = condition['operator']
        value = condition['value']
        unit = condition['unit']

        case operator
        when 'equal_to'
          scope.where(field => value)
        when 'not_equal_to'
          scope.where.not(field => value)
        when 'is_present'
          scope.where.not(field => nil)
        when 'is_not_present'
          scope.where(field => nil)
        when 'contains'
          if field == 'label'
            scope.where("cached_label_list LIKE ?", "%#{value}%")
          else
            scope.where("#{field}::text LIKE ?", "%#{value}%")
          end
        when 'not_contains'
          if field == 'label'
            scope.where("cached_label_list NOT LIKE ? OR cached_label_list IS NULL", "%#{value}%")
          else
            scope.where("#{field}::text NOT LIKE ? OR #{field} IS NULL", "%#{value}%")
          end
        when 'older_than'
          scope.where("#{field} < ?", threshold_time(value, unit))
        when 'newer_than'
          scope.where("#{field} > ?", threshold_time(value, unit))
        else
          scope
        end
      end

      def threshold_time(value, unit)
        val = value.to_i
        case unit
        when 'minutes' then val.minutes.ago
        when 'hours'   then val.hours.ago
        when 'days'    then val.days.ago
        when 'weeks'   then val.weeks.ago
        else val.hours.ago
        end
      end

      def apply_actions(rule, conversations, execution)
        acted = 0
        errors = []

        conversations.find_each do |conversation|
          rule.actions.each do |action|
            ActionApplicator.new(conversation, action).perform
          end
          acted += 1
        rescue StandardError => e
          errors << { conversation_id: conversation.id, error: e.message }
        end

        execution.update!(errors: errors) if errors.any?
        acted
      end
    end
  end
end
```

### 4.2 ScheduledRules::ActionApplicator

```ruby
# app/services/overlay/scheduled_rules/action_applicator.rb
module Overlay
  module ScheduledRules
    class ActionApplicator
      def initialize(conversation, action)
        @conversation = conversation
        @action = action
      end

      def perform
        case @action['action_type']
        when 'assign_team'
          @conversation.update!(team_id: @action['value'].to_i)
        when 'assign_agent'
          agent = User.find(@action['value'].to_i)
          @conversation.update!(assignee: agent)
        when 'unassign_agent'
          @conversation.update!(assignee: nil)
        when 'add_label'
          labels = @conversation.label_list + [@action['value']]
          @conversation.update!(label_list: labels.uniq)
        when 'remove_label'
          labels = @conversation.label_list - [@action['value']]
          @conversation.update!(label_list: labels)
        when 'change_status'
          @conversation.update!(status: @action['value'])
        when 'change_priority'
          @conversation.update!(priority: @action['value'])
        when 'send_notification'
          send_notification(@action['value'])
        when 'add_note'
          @conversation.messages.create!(
            message_type: :activity,
            content: @action['value'],
            account_id: @conversation.account_id,
            inbox_id: @conversation.inbox_id
          )
        when 'send_webhook'
          send_webhook(@action['value'])
        end
      end

      private

      def send_notification(config)
        case config['type']
        when 'webhook'
          url = config['url']
          message = interpolate_message(config['message'])
          HTTParty.post(url, body: { text: message }.to_json, headers: { 'Content-Type' => 'application/json' })
        end
      end

      def send_webhook(config)
        url = config['url']
        payload = {
          conversation_id: @conversation.id,
          display_id: @conversation.display_id,
          status: @conversation.status,
          assignee_id: @conversation.assignee_id,
          team_id: @conversation.team_id,
          inbox_id: @conversation.inbox_id,
          last_activity_at: @conversation.last_activity_at&.iso8601,
          labels: @conversation.label_list,
          priority: @conversation.priority,
          rule_name: 'scheduled_rule'  # for traceability
        }
        HTTParty.post(url, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
      end

      def interpolate_message(template)
        return '' unless template

        template
          .gsub('{{display_id}}', @conversation.display_id.to_s)
          .gsub('{{status}}', @conversation.status.to_s)
          .gsub('{{assignee}}', @conversation.assignee&.name || 'Unassigned')
          .gsub('{{inbox}}', @conversation.inbox&.name || '')
          .gsub('{{team}}', @conversation.team&.name || 'No team')
          .gsub('{{priority}}', @conversation.priority.to_s)
          .gsub('{{last_activity}}', @conversation.last_activity_at&.iso8601 || '')
      end
    end
  end
end
```

---

## 5. Job

### 5.1 ScheduledRules::EvaluateJob

```ruby
# app/jobs/overlay/scheduled_rules/evaluate_job.rb
module Overlay
  module ScheduledRules
    class EvaluateJob < ApplicationJob
      queue_as :low

      def perform
        Overlay::ScheduledRules::EvaluateService.new.perform
      end
    end
  end
end
```

### 5.2 Sidekiq-cron schedule

```yaml
# config/schedule.yml (append to existing)
# === COMMUNITY OVERLAY: Scheduled Rules (start) ===
overlay_scheduled_rules_evaluate:
  cron: "*/5 * * * *"  # every 5 minutes
  class: "Overlay::ScheduledRules::EvaluateJob"
  queue: low
  description: "Evaluate scheduled automation rules"
# === COMMUNITY OVERLAY: Scheduled Rules (end) ===
```

---

## 6. Controller

### 6.1 ScheduledRulesController

```ruby
# app/controllers/api/v1/accounts/overlay/scheduled_rules_controller.rb
module Api::V1::Accounts::Overlay
  class ScheduledRulesController < Api::V1::Accounts::BaseController
    before_action :authorize_request
    before_action :set_rule, only: [:show, :update, :destroy, :toggle, :execute_now]

    def index
      # GET /api/v1/accounts/:account_id/overlay/scheduled_rules
      # Returns all scheduled rules with last_evaluated_at and last_match_count
    end

    def show
      # GET /api/v1/accounts/:account_id/overlay/scheduled_rules/:id
      # Includes recent executions
    end

    def create
      # POST /api/v1/accounts/:account_id/overlay/scheduled_rules
      # Body: { name, description, conditions, actions, check_interval_minutes, enabled }
    end

    def update
      # PATCH /api/v1/accounts/:account_id/overlay/scheduled_rules/:id
    end

    def destroy
      # DELETE /api/v1/accounts/:account_id/overlay/scheduled_rules/:id
    end

    def toggle
      # POST /api/v1/accounts/:account_id/overlay/scheduled_rules/:id/toggle
      # Toggles enabled/disabled
    end

    def execute_now
      # POST /api/v1/accounts/:account_id/overlay/scheduled_rules/:id/execute_now
      # Runs the rule immediately (for testing/debugging)
    end

    private

    def authorize_request
      authorize Overlay::ScheduledRule
    end

    def set_rule
      @rule = Current.account.overlay_scheduled_rules.find(params[:id])
    end

    def scheduled_rule_params
      params.require(:scheduled_rule).permit(
        :name, :description, :check_interval_minutes, :enabled,
        conditions: [:field, :operator, :value, :unit],
        actions: [:action_type, :value, value: {}]
      )
    end
  end
end
```

### 6.2 Account association

```ruby
# In app/models/account.rb
has_many :overlay_scheduled_rules, class_name: 'Overlay::ScheduledRule', dependent: :destroy
```

---

## 7. Routes

```ruby
# config/routes.rb — inside accounts scope
# === COMMUNITY OVERLAY: Scheduled Rules (start) ===
namespace :overlay do
  resources :scheduled_rules do
    member do
      post :toggle
      post :execute_now
    end
  end
end
# === COMMUNITY OVERLAY: Scheduled Rules (end) ===
```

---

## 8. Pundit Policy

```ruby
# app/policies/overlay/scheduled_rule_policy.rb
module Overlay
  class ScheduledRulePolicy < ApplicationPolicy
    def index?
      @account_user.administrator? || @account_user.has_permission?('automation_manage')
    end

    def show?
      index?
    end

    def create?
      index?
    end

    def update?
      index?
    end

    def destroy?
      index?
    end

    def toggle?
      index?
    end

    def execute_now?
      @account_user.administrator?  # only full admin can force-run
    end
  end
end
```

---

## 9. Frontend

### 9.1 Component tree

```
app/javascript/dashboard/components-next/overlay/scheduled-rules/
  ScheduledRulesIndex.vue          -- list all rules with status indicators
  ScheduledRuleForm.vue            -- create/edit form with condition/action builders
  ConditionBuilder.vue             -- dynamic condition row builder
  ConditionRow.vue                 -- single condition: field dropdown, operator dropdown, value input
  ActionBuilder.vue                -- dynamic action row builder
  ActionRow.vue                    -- single action: type dropdown, value input
  ScheduledRuleExecutionLog.vue    -- execution history table (matched, acted, errors)
  useScheduledRules.js             -- composable: CRUD + toggle + execute_now
```

### 9.2 Pinia store

```
app/javascript/dashboard/store-next/overlay/scheduledRules.js
```

State: `{ rules: [], loading: false, selectedRule: null }`
Actions: `fetchRules(accountId)`, `createRule(accountId, payload)`, `updateRule(accountId, id, payload)`, `deleteRule(accountId, id)`, `toggleRule(accountId, id)`, `executeNow(accountId, id)`
Getters: `activeRules`, `ruleById(id)`

### 9.3 Route registration

```javascript
// app/javascript/dashboard/routes/dashboard/settings/overlay/scheduledRules.routes.js
export default {
  path: 'overlay-scheduled-rules',
  name: 'overlay_scheduled_rules',
  meta: { permissions: ['administrator'] },
  component: () => import('../../../components-next/overlay/scheduled-rules/ScheduledRulesIndex.vue'),
};
```

### 9.4 Settings sidebar entry

```javascript
{
  icon: 'clock',
  label: 'SCHEDULED_RULES',
  toState: 'overlay_scheduled_rules',
  toStateName: 'overlay_scheduled_rules',
  showOnlyToAdmins: true,
}
```

### 9.5 UI behavior

**Rules list page:**
- Table: Name, Status (enabled/disabled toggle), Interval, Last Run, Last Match Count, Actions (edit/delete/run now)
- "Run Now" button for manual execution (admin only)
- Green dot for enabled, grey for disabled

**Create/Edit form:**
- Name, Description fields
- Check interval dropdown: 5 min, 15 min, 30 min, 1 hour, 4 hours, 12 hours, 24 hours
- **Condition builder:**
  - "Add condition" button adds a new ConditionRow
  - Each row: Field dropdown → Operator dropdown (filtered by field type) → Value input (type varies: text, number, dropdown for enums, duration picker for time operators)
  - All conditions are AND logic (all must match)
  - Remove button per row
- **Action builder:**
  - "Add action" button adds a new ActionRow
  - Each row: Action type dropdown → Value input (varies: team dropdown, agent dropdown, label text, status dropdown, priority dropdown, URL + message for notifications)
  - Multiple actions executed in order
  - Remove button per row
- **Execution log:** Last 20 executions with timestamp, matched count, acted count, errors expandable

---

## 10. Test Matrix

### 10.1 Model specs

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/models/scheduled_rule_spec.rb` | Valid rule saves |
| same | Rejects empty conditions |
| same | Rejects empty actions |
| same | Rejects invalid field name in conditions |
| same | Rejects invalid operator in conditions |
| same | Rejects invalid action_type |
| same | check_interval_minutes must be >= 5 |
| same | check_interval_minutes must be <= 1440 |
| same | Name unique per account |
| same | due_for_evaluation scope returns rules past their interval |
| same | due_for_evaluation skips disabled rules |
| same | due_for_evaluation includes rules never evaluated |

### 10.2 Service specs

| Test file | Test description | Details |
|-----------|-----------------|---------|
| `spec/overlay/services/scheduled_rules/evaluate_service_spec.rb` | **Stale ticket reopen** | Rule: status=resolved, last_activity_at older_than 48 hours. Action: change_status=open, add_label=reopened. Create matching conversation. Run evaluate. Verify status changed and label added. |
| same | **Escalation after 4h no response** | Rule: status=open, first_reply_created_at is_not_present, created_at older_than 4 hours. Action: change_priority=high, assign_team=escalation. Verify priority and team changed. |
| same | **Auto-reassign unattended** | Rule: status=open, assignee_id is_present, last_activity_at older_than 24 hours, waiting_since is_present. Action: unassign_agent, add_label=needs_attention. Verify agent removed and label added. |
| same | **Label-based routing** | Rule: label contains "vip", team_id is_not_present. Action: assign_team=vip_team. Verify team assigned. |
| same | **Non-matching conversations are not affected** | Rule matches 3 of 10 conversations. Verify only 3 are modified. |
| same | **Disabled rule is skipped** | Rule with enabled=false. Verify not evaluated. |
| same | **Rule not due yet is skipped** | Rule evaluated 2 minutes ago with 15-min interval. Verify not re-evaluated. |
| same | **Multiple actions execute in order** | Rule with assign_team + add_label + change_priority. Verify all three applied. |
| same | **Error in one conversation doesn't stop others** | One conversation fails (e.g., invalid team_id). Verify others still processed and error logged. |
| same | **Execution log records results** | Verify ScheduledRuleExecution row with correct counts. |
| `spec/overlay/services/scheduled_rules/action_applicator_spec.rb` | Each action type applies correctly | Test all 10 action types individually |
| same | send_notification interpolates message template | Verify {{display_id}} etc. replaced |
| same | Invalid action_type raises error | Verify graceful handling |

### 10.3 Controller specs

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/controllers/scheduled_rules_controller_spec.rb` | Admin can CRUD rules |
| same | Admin can toggle rule |
| same | Admin can execute_now |
| same | Agent with automation_manage can CRUD |
| same | Agent without automation_manage gets 403 |
| same | Only admin can execute_now (not automation_manage) |
| same | Rules scoped to current account |
| same | Invalid conditions rejected with 422 |
| same | Invalid actions rejected with 422 |

### 10.4 Frontend specs (Vitest)

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/frontend/scheduled-rules/ScheduledRulesIndex.spec.js` | Renders rule list with toggle switches |
| `spec/overlay/frontend/scheduled-rules/ConditionBuilder.spec.js` | Can add/remove condition rows |
| same | Field dropdown filters operators correctly |
| `spec/overlay/frontend/scheduled-rules/ActionBuilder.spec.js` | Can add/remove action rows |
| same | Action type dropdown shows correct value input |
| `spec/overlay/frontend/scheduled-rules/ScheduledRuleExecutionLog.spec.js` | Renders execution history |

---

## 11. Common Freshdesk Supervisor Rule Patterns to Port

These are the rules most commonly found in Freshdesk Supervisor automation. Each should be testable as a ScheduledRule:

| # | Freshdesk pattern | Conditions mapping | Actions mapping |
|---|-------------------|-------------------|-----------------|
| 1 | Reopen stale resolved tickets after 48h | status=resolved, last_activity_at older_than 48h | change_status=open, add_label=auto-reopened |
| 2 | Escalate tickets with no first response after 4h | status=open, first_reply_created_at is_not_present, created_at older_than 4h | change_priority=high, send_notification |
| 3 | Auto-assign unassigned tickets after 15m | status=open, assignee_id is_not_present, created_at older_than 15m | assign_team=default_team |
| 4 | Notify on high-priority ticket with no activity for 2h | priority=high, last_activity_at older_than 2h, status=open | send_notification (Slack webhook) |
| 5 | Auto-resolve pending tickets after 7 days | status=pending, last_activity_at older_than 7d | change_status=resolved, add_note="Auto-resolved after 7 days" |
| 6 | Tag VIP contacts for priority routing | custom_attributes.vip=true, team_id is_not_present | assign_team=vip_team, change_priority=high |
| 7 | Clean up snoozed tickets past snooze date | status=snoozed, snoozed_until older_than 0h | change_status=open |

---

## 12. Edge Cases

1. **Large result sets:** A rule that matches 10,000 conversations could cause a long-running job. Use `find_each` with batching (1000 per batch). Add a configurable `max_conversations_per_run` limit (default: 500) to prevent runaway execution.
2. **Infinite loops:** A rule that changes status to "open" could match conversations that were already opened by a previous run. Mitigation: The `last_activity_at` is updated when the status changes, so the `older_than` condition naturally excludes recently-modified conversations. Also, rules should be designed to be idempotent — adding a label that already exists is a no-op.
3. **SQL injection via condition values:** All condition values are parameterized in the `where` calls (using `?` placeholders). Never interpolate condition values directly into SQL strings.
4. **Custom attribute field injection:** The `custom_attributes.KEY` field pattern needs sanitization — the KEY part must be validated to prevent SQL injection via crafted JSONB path expressions.
5. **Webhook failures:** If a `send_notification` or `send_webhook` action fails (network error, 5xx), log the error in the execution record but continue processing other conversations and actions. Do not retry in the same run.
6. **Clock drift between nodes:** If Chatwoot runs on multiple Sidekiq workers, the cron job should use a distributed lock (e.g., `SidekiqUniqueJobs` or Redis-based lock) to prevent duplicate execution.

---

## 13. Upstream Rebase Impact Assessment

**Risk: LOW.**

- All code is in new files under `overlay/` namespace.
- Only touch points to upstream code:
  - `Account` model: `has_many :overlay_scheduled_rules` (single line)
  - Sidekiq cron config: append to schedule file (clearly marked)
  - Routes: clearly-marked block
- No policy file modifications (uses its own policy).
- No conversation model modifications (queries only, no associations needed).

**Rebase action:** Verify Account association and cron config survive rebase. Run full test suite.

---

## 14. Security Considerations

1. **Admin-only CRUD:** Only administrators or users with `automation_manage` permission can create/edit rules.
2. **execute_now is admin-only:** Force-running a rule could have wide blast radius. Restricted to full administrators.
3. **SQL injection prevention:** All condition values are parameterized. The `custom_attributes.KEY` pattern must validate KEY against alphanumeric + underscore only.
4. **Webhook URL validation:** Validate that `send_notification` and `send_webhook` URLs are HTTPS. No HTTP (cleartext) webhooks. No internal network URLs (SSRF prevention — validate against private IP ranges).
5. **Rate limiting on webhooks:** If a rule matches 500 conversations and each fires a webhook, that is 500 outgoing HTTP requests. Add a per-rule, per-run webhook count limit (default: 50) with overflow logged.
6. **Execution log retention:** Purge execution logs older than 30 days. Create a cleanup job.

---

## 15. Definition of Done

- [ ] Migration for `overlay_scheduled_rules` table
- [ ] Migration for `overlay_scheduled_rule_executions` table
- [ ] `Overlay::ScheduledRule` model with condition/action validation
- [ ] `Overlay::ScheduledRuleExecution` model
- [ ] `EvaluateService` walks enabled rules, evaluates conditions, applies actions
- [ ] `ActionApplicator` handles all 10 action types
- [ ] Sidekiq cron job registered every 5 minutes
- [ ] `ScheduledRulesController` with CRUD + toggle + execute_now
- [ ] `ScheduledRulePolicy` — admin or automation_manage
- [ ] Routes in clearly-marked overlay block
- [ ] All model specs pass (validation, scopes)
- [ ] All service specs pass (7 Freshdesk Supervisor pattern tests + edge cases)
- [ ] All controller specs pass (CRUD, auth, validation)
- [ ] Vue ScheduledRulesIndex renders in Settings
- [ ] Vue ConditionBuilder allows adding/removing conditions with correct field/operator filtering
- [ ] Vue ActionBuilder allows adding/removing actions with correct value inputs
- [ ] Vue ExecutionLog shows history
- [ ] Vitest frontend specs pass
- [ ] SQL injection prevention verified for custom_attributes field
- [ ] Webhook SSRF prevention verified (no private IP, HTTPS only)
- [ ] `OVERLAY.md` entry written
