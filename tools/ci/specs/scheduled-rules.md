# Spec: Scheduled Rules (Time-Based Automation)

You are implementing time-based automation rules for Chatwoot. You read ONLY this file. No other plan docs exist for you.

## Goal

Replace Freshdesk "Supervisor" rules: scan conversations periodically, apply actions based on time-based conditions ("if open for 48h with no response, add label and notify"). Chatwoot's built-in automation is event-based only. This feature fills the time-based gap.

## Branch

`feature/scheduled-rules-sidecar` (from `community-overlay`)

## Context

**CONDITIONAL BUILD:** Only built if Freshdesk Supervisor rule audit shows >30 load-bearing rules.

No new gems needed. Uses `sidekiq-cron` (already added for SLA engine feature).

Chatwoot's community `AutomationRule` model handles event-based rules (`conversation_created`, `message_created`). We add a separate `ScheduledRule` model for time-based evaluation.

**All new code goes in `overlay/` tree or uses `Overlay::` namespace.**

---

## Step-by-step implementation order (TDD)

Do these IN ORDER. Write tests BEFORE implementation for each step.

### Step 1: Migration — overlay_scheduled_rules table

```ruby
# overlay/db/migrate/YYYYMMDDHHMMSS_overlay_scheduled_create_scheduled_rules.rb
class OverlayScheduledCreateScheduledRules < ActiveRecord::Migration[7.0]
  def change
    create_table :overlay_scheduled_rules do |t|
      t.string  :name,                     null: false
      t.text    :description
      t.jsonb   :conditions,               null: false, default: []
      t.jsonb   :actions,                   null: false, default: []
      t.integer :check_interval_minutes,    null: false, default: 15
      t.boolean :enabled,                   null: false, default: true
      t.datetime :last_evaluated_at
      t.integer :last_match_count,          default: 0
      t.bigint  :account_id,               null: false

      t.timestamps
    end

    add_index :overlay_scheduled_rules, :account_id
    add_index :overlay_scheduled_rules, [:account_id, :enabled]
    add_foreign_key :overlay_scheduled_rules, :accounts
  end
end
```

### Step 2: Migration — overlay_scheduled_rule_executions table (execution log)

```ruby
# overlay/db/migrate/YYYYMMDDHHMMSS_overlay_scheduled_create_rule_executions.rb
class OverlayScheduledCreateRuleExecutions < ActiveRecord::Migration[7.0]
  def change
    create_table :overlay_scheduled_rule_executions do |t|
      t.bigint   :scheduled_rule_id,       null: false
      t.integer  :conversations_matched,   null: false, default: 0
      t.integer  :conversations_acted,     null: false, default: 0
      t.jsonb    :errors,                  default: []
      t.datetime :started_at,              null: false
      t.datetime :finished_at
      t.bigint   :account_id,             null: false

      t.timestamps
    end

    add_index :overlay_scheduled_rule_executions, :scheduled_rule_id,
              name: 'index_overlay_sre_on_scheduled_rule_id'
    add_index :overlay_scheduled_rule_executions, :account_id,
              name: 'index_overlay_sre_on_account_id'
    add_index :overlay_scheduled_rule_executions, :created_at,
              name: 'index_overlay_sre_on_created_at'
    add_foreign_key :overlay_scheduled_rule_executions, :overlay_scheduled_rules,
                    column: :scheduled_rule_id
    add_foreign_key :overlay_scheduled_rule_executions, :accounts
  end
end
```

### Step 3: Overlay::ScheduledRule model

```ruby
# overlay/app/models/overlay/scheduled_rule.rb
module Overlay
  class ScheduledRule < ApplicationRecord
    self.table_name = 'overlay_scheduled_rules'

    belongs_to :account
    has_many :scheduled_rule_executions,
             class_name: 'Overlay::ScheduledRuleExecution',
             dependent: :destroy

    validates :name, presence: true, uniqueness: { scope: :account_id }
    validates :conditions, presence: true
    validates :actions, presence: true
    validates :check_interval_minutes, presence: true,
              numericality: { greater_than_or_equal_to: 5, less_than_or_equal_to: 1440 }

    validate :conditions_format
    validate :actions_format

    scope :active, -> { where(enabled: true) }
    scope :due_for_evaluation, lambda {
      active.where(
        "last_evaluated_at IS NULL OR last_evaluated_at < NOW() - (check_interval_minutes || ' minutes')::interval"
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

### Step 4: Overlay::ScheduledRuleExecution model

```ruby
# overlay/app/models/overlay/scheduled_rule_execution.rb
module Overlay
  class ScheduledRuleExecution < ApplicationRecord
    self.table_name = 'overlay_scheduled_rule_executions'

    belongs_to :scheduled_rule, class_name: 'Overlay::ScheduledRule'
    belongs_to :account
  end
end
```

Add association to Account model:
```ruby
# In app/models/account.rb — add:
has_many :overlay_scheduled_rules, class_name: 'Overlay::ScheduledRule', dependent: :destroy
```

### Step 5: ActionApplicator service

Applies a single action to a single conversation. Separated from the evaluator for testability.

```ruby
# overlay/app/services/overlay/scheduled_rules/action_applicator.rb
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
          url = validate_url!(config['url'])
          message = interpolate_message(config['message'])
          HTTParty.post(url, body: { text: message }.to_json,
                        headers: { 'Content-Type' => 'application/json' },
                        timeout: 10)
        end
      end

      def send_webhook(config)
        url = validate_url!(config['url'])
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
          rule_name: 'scheduled_rule'
        }
        HTTParty.post(url, body: payload.to_json,
                      headers: { 'Content-Type' => 'application/json' },
                      timeout: 10)
      end

      # SECURITY: Validate webhook URLs — HTTPS only, no private IPs
      def validate_url!(url)
        uri = URI.parse(url)
        raise "Webhook URL must be HTTPS" unless uri.scheme == 'https'

        resolved = Resolv.getaddress(uri.host)
        ip = IPAddr.new(resolved)
        raise "Webhook URL must not point to private network" if ip.private?

        url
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

### Step 6: EvaluateService (condition evaluator + orchestrator)

This is the core engine. It walks all due rules, builds ActiveRecord queries from JSONB conditions, and applies actions.

```ruby
# overlay/app/services/overlay/scheduled_rules/evaluate_service.rb
module Overlay
  module ScheduledRules
    class EvaluateService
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

        # SECURITY: Validate field name to prevent SQL injection
        unless Overlay::ScheduledRule::VALID_FIELDS.include?(field) ||
               (field&.start_with?('custom_attributes.') && field.match?(/\Acustom_attributes\.\w+\z/))
          return scope.none
        end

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
            scope.where("cached_label_list LIKE ?", "%#{sanitize_like(value)}%")
          else
            scope.where("#{quoted_field(field)}::text LIKE ?", "%#{sanitize_like(value)}%")
          end
        when 'not_contains'
          if field == 'label'
            scope.where("cached_label_list NOT LIKE ? OR cached_label_list IS NULL",
                        "%#{sanitize_like(value)}%")
          else
            scope.where("#{quoted_field(field)}::text NOT LIKE ? OR #{quoted_field(field)} IS NULL",
                        "%#{sanitize_like(value)}%")
          end
        when 'older_than'
          scope.where("#{quoted_field(field)} < ?", threshold_time(value, unit))
        when 'newer_than'
          scope.where("#{quoted_field(field)} > ?", threshold_time(value, unit))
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

      # Prevent SQL injection in LIKE patterns
      def sanitize_like(value)
        value.to_s.gsub('%', '\\%').gsub('_', '\\_')
      end

      # Quote field names to prevent injection
      def quoted_field(field)
        if field.start_with?('custom_attributes.')
          key = field.sub('custom_attributes.', '')
          "custom_attributes->>'#{key.gsub("'", "''")}'"
        else
          ActiveRecord::Base.connection.quote_column_name(field)
        end
      end
    end
  end
end
```

### Step 7: EvaluateJob (Sidekiq cron)

```ruby
# overlay/app/jobs/overlay/scheduled_rules/evaluate_job.rb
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

Register in sidekiq-cron schedule:
```yaml
# config/schedule.yml — append:
# === COMMUNITY OVERLAY: Scheduled Rules (start) ===
overlay_scheduled_rules_evaluate:
  cron: "*/5 * * * *"
  class: "Overlay::ScheduledRules::EvaluateJob"
  queue: low
  description: "Evaluate scheduled automation rules"
# === COMMUNITY OVERLAY: Scheduled Rules (end) ===
```

### Step 8: ScheduledRulesController

```ruby
# overlay/app/controllers/api/v1/accounts/overlay/scheduled_rules_controller.rb
module Api::V1::Accounts::Overlay
  class ScheduledRulesController < Api::V1::Accounts::BaseController
    before_action :authorize_request
    before_action :set_rule, only: [:show, :update, :destroy, :toggle, :execute_now]

    def index
      rules = Current.account.overlay_scheduled_rules.order(created_at: :desc)
      render json: { data: rules }
    end

    def show
      executions = @rule.scheduled_rule_executions
                        .order(created_at: :desc)
                        .limit(20)
      render json: { data: @rule, executions: executions }
    end

    def create
      rule = Current.account.overlay_scheduled_rules.new(scheduled_rule_params)
      rule.save!
      render json: { data: rule }, status: :created
    end

    def update
      @rule.update!(scheduled_rule_params)
      render json: { data: @rule }
    end

    def destroy
      @rule.destroy!
      head :ok
    end

    def toggle
      @rule.update!(enabled: !@rule.enabled)
      render json: { data: @rule }
    end

    def execute_now
      # Admin-only: run the rule immediately
      Overlay::ScheduledRules::EvaluateService.new.send(:evaluate_rule, @rule)
      @rule.reload
      render json: { data: @rule, message: "Rule executed. Matched: #{@rule.last_match_count}" }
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

### Step 9: Pundit Policy

```ruby
# overlay/app/policies/overlay/scheduled_rule_policy.rb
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
      @account_user.administrator?  # only full admin, not automation_manage
    end
  end
end
```

### Step 10: Routes

```ruby
# config/routes.rb — inside accounts scope, add:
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

### Step 11: Vue — Scheduled Rules UI

```
overlay/app/javascript/dashboard/components-next/overlay/scheduled-rules/
  ScheduledRulesIndex.vue          -- list all rules with status indicators
  ScheduledRuleForm.vue            -- create/edit form
  ConditionBuilder.vue             -- dynamic condition row builder
  ConditionRow.vue                 -- single condition: field, operator, value
  ActionBuilder.vue                -- dynamic action row builder
  ActionRow.vue                    -- single action: type, value
  ScheduledRuleExecutionLog.vue    -- execution history table
  useScheduledRules.js             -- composable: CRUD + toggle + execute_now
```

**ScheduledRulesIndex.vue behavior:**
- Table columns: Name, Status (enabled/disabled toggle), Interval, Last Run, Last Match Count, Actions (edit/delete/run now)
- "Run Now" button for manual execution (admin only)
- Green dot = enabled, grey = disabled
- "New Rule" button opens ScheduledRuleForm

**ScheduledRuleForm.vue behavior:**
- Name, Description text fields
- Check interval dropdown: 5 min, 15 min, 30 min, 1 hour, 4 hours, 12 hours, 24 hours
- **Condition builder:**
  - "Add condition" button adds a ConditionRow
  - Each row: Field dropdown > Operator dropdown (filtered by field type) > Value input (text/number/dropdown/duration picker depending on field and operator)
  - All conditions are AND logic
  - Remove button per row
- **Action builder:**
  - "Add action" button adds an ActionRow
  - Each row: Action type dropdown > Value input (team dropdown, agent dropdown, label text, status dropdown, priority dropdown, URL + message for notifications)
  - Multiple actions, executed in order
  - Remove button per row
- **Execution log:** Last 20 executions with timestamp, matched count, acted count, expandable errors

**Condition field/operator mapping for the UI:**

| Field | Allowed operators | Value input type |
|-------|-------------------|-----------------|
| status | equal_to, not_equal_to | Dropdown: open, resolved, pending, snoozed |
| priority | equal_to, not_equal_to, is_present, is_not_present | Dropdown: low, medium, high, urgent |
| assignee_id | equal_to, not_equal_to, is_present, is_not_present | Agent dropdown |
| team_id | equal_to, not_equal_to, is_present, is_not_present | Team dropdown |
| inbox_id | equal_to, not_equal_to | Inbox dropdown |
| label | contains, not_contains | Text input |
| created_at | older_than, newer_than | Number + unit dropdown (minutes/hours/days/weeks) |
| last_activity_at | older_than, newer_than | Number + unit dropdown |
| first_reply_created_at | is_present, is_not_present, older_than, newer_than | Number + unit (for time ops) |
| waiting_since | is_present, is_not_present, older_than | Number + unit |
| snoozed_until | older_than, newer_than | Number + unit |
| custom_attributes.* | equal_to, not_equal_to, is_present, is_not_present | Text input |

**Pinia store:**
```
overlay/app/javascript/dashboard/store-next/overlay/scheduledRules.js
```
State: `{ rules: [], loading: false, selectedRule: null }`
Actions: `fetchRules(accountId)`, `createRule(accountId, payload)`, `updateRule(accountId, id, payload)`, `deleteRule(accountId, id)`, `toggleRule(accountId, id)`, `executeNow(accountId, id)`
Getters: `activeRules`, `ruleById(id)`

**Route registration:**
```javascript
// overlay/app/javascript/dashboard/routes/dashboard/settings/overlay/scheduledRules.routes.js
export default {
  path: 'overlay-scheduled-rules',
  name: 'overlay_scheduled_rules',
  meta: { permissions: ['administrator'] },
  component: () => import('../../../components-next/overlay/scheduled-rules/ScheduledRulesIndex.vue'),
};
```

**Settings sidebar entry:**
```javascript
{
  icon: 'clock',
  label: 'SCHEDULED_RULES',
  toState: 'overlay_scheduled_rules',
  toStateName: 'overlay_scheduled_rules',
  showOnlyToAdmins: true,
}
```

---

## Test matrix

Write ALL tests before or alongside implementation. Every test file below is mandatory.

### Model specs

File: `spec/overlay/models/scheduled_rule_spec.rb`

| Test | Assertion |
|------|-----------|
| Valid rule saves | All required fields present |
| Rejects empty conditions | Validation error |
| Rejects empty actions | Validation error |
| Rejects invalid field name in conditions | Error on conditions |
| Rejects invalid operator | Error on conditions |
| Rejects invalid action_type | Error on actions |
| check_interval_minutes >= 5 | Rejects 4 |
| check_interval_minutes <= 1440 | Rejects 1441 |
| Name unique per account | Uniqueness violation |
| due_for_evaluation returns rules past their interval | Evaluated 20 min ago with 15-min interval |
| due_for_evaluation skips disabled rules | enabled=false excluded |
| due_for_evaluation includes never-evaluated rules | last_evaluated_at IS NULL |
| Allows custom_attributes.* fields | `custom_attributes.vip` is valid |

### Service specs — EvaluateService (Freshdesk Supervisor pattern tests)

File: `spec/overlay/services/scheduled_rules/evaluate_service_spec.rb`

These tests simulate the 7 most common Freshdesk Supervisor patterns. Each test creates the rule, creates matching and non-matching conversations, runs the evaluator, and verifies results.

| # | Test name | Rule conditions | Rule actions | Setup | Assertion |
|---|-----------|----------------|--------------|-------|-----------|
| 1 | **Stale ticket reopen after 48h** | status=resolved, last_activity_at older_than 48 hours | change_status=open, add_label=auto-reopened | Create 3 resolved convos: 1 resolved 72h ago, 1 resolved 24h ago, 1 resolved 96h ago | Only 2 convos (72h and 96h) changed to open and labeled. 24h convo untouched. |
| 2 | **Escalation after 4h no first response** | status=open, first_reply_created_at is_not_present, created_at older_than 4 hours | change_priority=high, assign_team=escalation_team | Create 3 open convos: 1 created 6h ago no reply, 1 created 2h ago no reply, 1 created 6h ago with reply | Only the 6h-no-reply convo escalated. |
| 3 | **Auto-reassign unattended after 24h** | status=open, assignee_id is_present, last_activity_at older_than 24 hours | unassign_agent, add_label=needs_attention | Create 2 assigned convos: 1 inactive 48h, 1 inactive 12h | Only 48h convo unassigned and labeled. |
| 4 | **Label-based VIP routing** | label contains "vip", team_id is_not_present | assign_team=vip_team | Create 3 convos: 1 labeled "vip" no team, 1 labeled "vip" with team, 1 labeled "standard" | Only first convo gets vip_team. |
| 5 | **Non-matching conversations unaffected** | status=open, priority=high | add_label=urgent-follow-up | Create 10 convos: 3 open+high, 7 other combinations | Only 3 modified. Other 7 unchanged. |
| 6 | **Disabled rule skipped** | Any valid conditions/actions, enabled=false | Any | Create matching convos | Zero convos affected. Rule not evaluated. |
| 7 | **Rule not due yet skipped** | Any, check_interval=15 | Any | Set last_evaluated_at to 2 minutes ago | Zero convos affected. Rule not re-evaluated. |
| 8 | **Multiple actions execute in order** | status=open | assign_team=X, add_label=escalated, change_priority=urgent | Create matching convo | All 3 actions applied to convo. |
| 9 | **Error in one convo does not stop others** | status=open | assign_team=999 (invalid for first), add_label=test | Create 3 convos, make first one fail | 2 convos processed, 1 error logged in execution record. |
| 10 | **Execution log records results** | status=open | add_label=tested | Create 5 matching convos | ScheduledRuleExecution row exists with conversations_matched=5, conversations_acted=5. |

### Service specs — ActionApplicator

File: `spec/overlay/services/scheduled_rules/action_applicator_spec.rb`

| Test | Assertion |
|------|-----------|
| assign_team sets team_id | conversation.team_id changed |
| assign_agent sets assignee | conversation.assignee changed |
| unassign_agent removes assignee | conversation.assignee is nil |
| add_label adds to label_list | Label present, no duplicates |
| remove_label removes from label_list | Label gone |
| change_status updates status | Status changed |
| change_priority updates priority | Priority changed |
| send_notification fires webhook with interpolated message | Stub HTTParty, verify URL and body |
| add_note creates activity message | Message created with correct content |
| send_webhook fires with conversation payload | Stub HTTParty, verify payload keys |
| interpolate_message replaces all placeholders | {{display_id}}, {{status}}, {{assignee}}, etc. |
| **SECURITY: rejects non-HTTPS webhook URL** | Raises error for http:// URL |
| **SECURITY: rejects private IP webhook URL** | Raises error for 10.x, 192.168.x URLs |

### Controller specs

File: `spec/overlay/controllers/scheduled_rules_controller_spec.rb`

| Test | Assertion |
|------|-----------|
| Admin can list rules | GET index returns 200 |
| Admin can create rule | POST returns 201 |
| Admin can update rule | PATCH returns 200 |
| Admin can delete rule | DELETE returns 200 |
| Admin can toggle rule | POST toggle flips enabled |
| Admin can execute_now | POST execute_now returns 200 with match count |
| Agent with automation_manage can CRUD | Returns 200 |
| Agent without automation_manage gets 403 | Forbidden |
| Only admin can execute_now, not automation_manage | 403 for non-admin |
| Rules scoped to current account | Can't see other account's rules |
| Invalid conditions rejected with 422 | Returns validation errors |
| Invalid actions rejected with 422 | Returns validation errors |

### Frontend specs (Vitest)

| File | Test |
|------|------|
| `ScheduledRulesIndex.spec.js` | Renders rule list with toggle switches |
| `ConditionBuilder.spec.js` | Can add/remove condition rows |
| `ConditionBuilder.spec.js` | Field dropdown filters operators correctly |
| `ActionBuilder.spec.js` | Can add/remove action rows |
| `ActionBuilder.spec.js` | Action type dropdown shows correct value input |
| `ScheduledRuleExecutionLog.spec.js` | Renders execution history |

---

## Edge cases to handle

1. **Large result sets:** A rule matching 10,000 conversations causes a long job. Use `find_each` with batching. Add a safety limit: max 500 conversations per rule per run. Log overflow.
2. **Infinite loops:** A rule that sets status=open could re-match on next run. Mitigated by `last_activity_at` moving forward when status changes, and by the `older_than` condition excluding recently-modified conversations.
3. **SQL injection via condition values:** All values parameterized with `?` placeholders. Never interpolate directly.
4. **Custom attribute field injection:** `custom_attributes.KEY` must match `/\Acustom_attributes\.\w+\z/`. Reject anything else.
5. **Webhook failures:** Log in execution record, continue processing. No retry in same run.
6. **Concurrent execution:** Use SidekiqUniqueJobs or Redis lock to prevent duplicate runs if multiple Sidekiq workers are active.

## Security

- CRUD restricted to admin or users with `automation_manage` permission
- `execute_now` restricted to full administrators only (wide blast radius)
- All condition values parameterized (no SQL injection)
- Custom attribute keys validated: alphanumeric + underscore only
- Webhook URLs: HTTPS only, no private IP ranges (SSRF prevention)
- Webhook rate limit: max 50 per rule per run (configurable)
- Execution logs purged after 30 days (create cleanup job)

## Condition and action JSON schemas (reference)

### Condition object

```json
{
  "field": "last_activity_at",
  "operator": "older_than",
  "value": "48",
  "unit": "hours"
}
```

Supported units for time operators: `minutes`, `hours`, `days`, `weeks`. Default: `hours`.

### Action object

```json
{
  "action_type": "add_label",
  "value": "stale"
}
```

For notification/webhook actions, value is an object:
```json
{
  "action_type": "send_notification",
  "value": {
    "type": "webhook",
    "url": "https://hooks.slack.com/services/...",
    "message": "Conversation #{{display_id}} stale for 48h"
  }
}
```

Available template variables: `{{display_id}}`, `{{status}}`, `{{assignee}}`, `{{inbox}}`, `{{team}}`, `{{priority}}`, `{{last_activity}}`.

## Definition of done

- [ ] Migration for `overlay_scheduled_rules` table
- [ ] Migration for `overlay_scheduled_rule_executions` table
- [ ] `Overlay::ScheduledRule` model with condition/action validation
- [ ] `Overlay::ScheduledRuleExecution` model
- [ ] `EvaluateService` walks enabled rules, evaluates conditions, applies actions
- [ ] `ActionApplicator` handles all 10 action types
- [ ] Sidekiq cron job registered (every 5 minutes, low queue)
- [ ] `ScheduledRulesController` with CRUD + toggle + execute_now
- [ ] `ScheduledRulePolicy` with admin-only execute_now
- [ ] Routes in clearly-marked overlay block
- [ ] All model specs pass (validation, scopes, custom_attributes.* fields)
- [ ] All evaluator specs pass (7 Freshdesk Supervisor patterns + edge cases)
- [ ] All action applicator specs pass (10 action types + security tests)
- [ ] All controller specs pass (CRUD, auth, validation)
- [ ] Vue ScheduledRulesIndex renders in Settings
- [ ] Vue ConditionBuilder with field/operator filtering
- [ ] Vue ActionBuilder with type-specific value inputs
- [ ] Vue ExecutionLog shows history
- [ ] Vitest frontend specs pass
- [ ] SQL injection prevention verified for custom_attributes field
- [ ] Webhook SSRF prevention verified (HTTPS only, no private IPs)
- [ ] `OVERLAY.md` entry written
