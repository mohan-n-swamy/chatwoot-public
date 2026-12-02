---
date: 2026-04-12
plan_id: F3
title: "Feature Spec: SLA Engine"
status: draft
track: overlay
wall_clock_hours: 70
risk_level: CRITICAL
dependencies:
  - "00-master-plan.md (locked)"
  - "01-audit-log.md (audit SLA policy changes)"
  - "02-custom-roles.md (sla_manage permission)"
  - "04-testing-strategy.md (test patterns)"
  - "Gemfile: business_time, sidekiq-cron gems added"
feeds_into:
  - "01-multi-agent-execution.md (Sonnet loop config)"
  - "03-pr-workflow.md (PR: feature/sla-engine)"
branch: feature/sla-engine
parent: "[[00-master-plan]]"
critical_path: true
---

# Feature Spec: SLA Engine

**Purpose:** Define response-time and resolution-time targets per inbox/priority. Attach them to conversations. Track elapsed time respecting business hours. Emit breach events. Display countdown timers in the agent UI.

**Gems:** `business_time` (MIT) for business-hours math. `sidekiq-cron` for periodic evaluation.

**Reference (read-only, do NOT copy):** `../chatwoot-upstream/enterprise/app/models/sla_policy.rb` (36 LOC), `applied_sla.rb` (77 LOC), `sla_event.rb` (87 LOC), `enterprise/app/services/sla/` directory, `enterprise/app/jobs/sla/` directory.

**This is the most complex overlay feature.** The business-hours time-math is where all the subtle bugs hide (DST transitions, public holidays, multi-day pauses, midnight boundaries). Budget extra review time.

---

## 1. Data Model

### 1.1 overlay_sla_policies table

```
db/migrate/<timestamp>_overlay_sla_create_sla_policies.rb

overlay_sla_policies
  id                              :bigint       PK
  name                            :string       NOT NULL
  description                     :text
  first_response_time_threshold   :integer                -- seconds (nil = not tracked)
  next_response_time_threshold    :integer                -- seconds (nil = not tracked)
  resolution_time_threshold       :integer                -- seconds (nil = not tracked)
  priority                        :integer       default 0  -- higher = overrides lower
  active                          :boolean       default true
  account_id                      :bigint       NOT NULL, FK → accounts
  created_at                      :datetime     NOT NULL
  updated_at                      :datetime     NOT NULL

Indexes:
  index_overlay_sla_policies_on_account_id              (account_id)
  index_overlay_sla_policies_on_account_id_and_active   (account_id, active)
  index_overlay_sla_policies_on_priority                (priority)
```

### 1.2 overlay_sla_policy_scopes table (which conversations a policy applies to)

```
db/migrate/<timestamp>_overlay_sla_create_sla_policy_scopes.rb

overlay_sla_policy_scopes
  id             :bigint       PK
  sla_policy_id  :bigint       NOT NULL, FK → overlay_sla_policies
  scope_type     :string       NOT NULL  -- "inbox", "team", "priority", "label"
  scope_value    :string       NOT NULL  -- inbox_id, team_id, priority name, label name
  created_at     :datetime     NOT NULL

Indexes:
  index_overlay_sla_policy_scopes_on_sla_policy_id  (sla_policy_id)
```

### 1.3 overlay_applied_slas table

```
db/migrate/<timestamp>_overlay_sla_create_applied_slas.rb

overlay_applied_slas
  id                      :bigint       PK
  conversation_id         :bigint       NOT NULL, FK → conversations
  sla_policy_id           :bigint       NOT NULL, FK → overlay_sla_policies
  sla_status              :integer      NOT NULL, default 0  -- enum: active(0), hit(1), missed(2)
  frt_due_at              :datetime              -- first response time deadline (business hours adjusted)
  frt_met_at              :datetime              -- when first response actually happened
  nrt_due_at              :datetime              -- next response time deadline (recalculated on each response)
  nrt_met_at              :datetime              -- latest next response met timestamp
  rt_due_at               :datetime              -- resolution time deadline
  rt_met_at               :datetime              -- when conversation was resolved
  paused_at               :datetime              -- when SLA timer was paused (snooze/pending)
  paused_duration_seconds :integer      default 0 -- cumulative paused time in seconds
  account_id              :bigint       NOT NULL, FK → accounts
  created_at              :datetime     NOT NULL
  updated_at              :datetime     NOT NULL

Indexes:
  index_overlay_applied_slas_on_conversation_id           (conversation_id) UNIQUE
  index_overlay_applied_slas_on_sla_policy_id             (sla_policy_id)
  index_overlay_applied_slas_on_account_id                (account_id)
  index_overlay_applied_slas_on_sla_status                (sla_status)
  index_overlay_applied_slas_on_frt_due_at                (frt_due_at) WHERE frt_met_at IS NULL
  index_overlay_applied_slas_on_rt_due_at                 (rt_due_at) WHERE rt_met_at IS NULL
```

### 1.4 overlay_sla_events table

```
db/migrate/<timestamp>_overlay_sla_create_sla_events.rb

overlay_sla_events
  id              :bigint       PK
  applied_sla_id  :bigint       NOT NULL, FK → overlay_applied_slas
  event_type      :integer      NOT NULL  -- enum: frt_met(0), frt_breached(1), nrt_met(2), nrt_breached(3), rt_met(4), rt_breached(5), paused(6), resumed(7)
  meta            :jsonb        default {}  -- additional context (e.g., which agent responded, time remaining)
  account_id      :bigint       NOT NULL, FK → accounts
  created_at      :datetime     NOT NULL

Indexes:
  index_overlay_sla_events_on_applied_sla_id    (applied_sla_id)
  index_overlay_sla_events_on_event_type        (event_type)
  index_overlay_sla_events_on_account_id        (account_id)
```

### 1.5 overlay_business_hours_configs table

Extends Chatwoot's built-in `working_hours` (which are per-inbox) with account-level business hours used by SLA calculations.

```
db/migrate/<timestamp>_overlay_sla_create_business_hours_configs.rb

overlay_business_hours_configs
  id          :bigint       PK
  name        :string       NOT NULL  -- "Default", "Weekend Support", etc.
  timezone    :string       NOT NULL  -- IANA timezone (e.g., "Asia/Kolkata")
  schedule    :jsonb        NOT NULL  -- { "0": null, "1": {"open": "09:00", "close": "18:00"}, ... }
                                      -- key = day_of_week (0=Sun), null = closed
  holidays    :date[]       default []  -- array of dates when office is closed
  account_id  :bigint       NOT NULL, FK → accounts
  created_at  :datetime     NOT NULL
  updated_at  :datetime     NOT NULL

Indexes:
  index_overlay_bh_configs_on_account_id  (account_id)
```

### 1.6 SlaPolicy → BusinessHoursConfig association

Add `business_hours_config_id :bigint, FK → overlay_business_hours_configs` to `overlay_sla_policies` table. If null, SLA uses 24/7 (no business hours adjustment).

---

## 2. Models

### 2.1 Overlay::SlaPolicy

```ruby
# app/models/overlay/sla_policy.rb
module Overlay
  class SlaPolicy < ApplicationRecord
    self.table_name = 'overlay_sla_policies'

    belongs_to :account
    belongs_to :business_hours_config, class_name: 'Overlay::BusinessHoursConfig', optional: true
    has_many :sla_policy_scopes, class_name: 'Overlay::SlaPolicyScope', dependent: :destroy
    has_many :applied_slas, class_name: 'Overlay::AppliedSla', dependent: :restrict_with_error

    validates :name, presence: true, uniqueness: { scope: :account_id }
    validates :first_response_time_threshold, numericality: { greater_than: 0 }, allow_nil: true
    validates :next_response_time_threshold, numericality: { greater_than: 0 }, allow_nil: true
    validates :resolution_time_threshold, numericality: { greater_than: 0 }, allow_nil: true
    validate :at_least_one_threshold

    audited only: [:name, :first_response_time_threshold, :next_response_time_threshold,
                   :resolution_time_threshold, :active, :priority], associated_with: :account

    accepts_nested_attributes_for :sla_policy_scopes, allow_destroy: true

    scope :active, -> { where(active: true) }
    scope :by_priority, -> { order(priority: :desc) }

    # Find the highest-priority active policy matching a conversation's attributes
    def self.matching_policy_for(conversation)
      active.by_priority.detect { |policy| policy.matches_conversation?(conversation) }
    end

    def matches_conversation?(conversation)
      return true if sla_policy_scopes.empty? # no scopes = applies to all

      sla_policy_scopes.all? do |scope|
        case scope.scope_type
        when 'inbox'    then conversation.inbox_id.to_s == scope.scope_value
        when 'team'     then conversation.team_id.to_s == scope.scope_value
        when 'priority' then conversation.priority.to_s == scope.scope_value
        when 'label'    then conversation.label_list.include?(scope.scope_value)
        else false
        end
      end
    end

    private

    def at_least_one_threshold
      if first_response_time_threshold.nil? && next_response_time_threshold.nil? && resolution_time_threshold.nil?
        errors.add(:base, 'At least one SLA threshold must be set')
      end
    end
  end
end
```

### 2.2 Overlay::AppliedSla

```ruby
# app/models/overlay/applied_sla.rb
module Overlay
  class AppliedSla < ApplicationRecord
    self.table_name = 'overlay_applied_slas'

    belongs_to :conversation
    belongs_to :sla_policy, class_name: 'Overlay::SlaPolicy'
    belongs_to :account
    has_many :sla_events, class_name: 'Overlay::SlaEvent', dependent: :destroy

    enum sla_status: { active: 0, hit: 1, missed: 2 }

    validates :conversation_id, uniqueness: true  # one active SLA per conversation

    scope :with_pending_frt, -> { where(frt_met_at: nil).where.not(frt_due_at: nil) }
    scope :with_pending_rt,  -> { where(rt_met_at: nil).where.not(rt_due_at: nil) }
    scope :not_paused,       -> { where(paused_at: nil) }
    scope :breachable,       -> { active.not_paused }

    def paused?
      paused_at.present?
    end

    def frt_breached?
      frt_due_at.present? && frt_met_at.nil? && Time.current > frt_due_at
    end

    def nrt_breached?
      nrt_due_at.present? && nrt_met_at.nil? && Time.current > nrt_due_at
    end

    def rt_breached?
      rt_due_at.present? && rt_met_at.nil? && Time.current > rt_due_at
    end

    def time_remaining_for(threshold_type)
      due_at = send("#{threshold_type}_due_at")
      return nil unless due_at

      met_at = send("#{threshold_type}_met_at")
      return 0 if met_at # already met

      [(due_at - Time.current).to_i, 0].max
    end
  end
end
```

### 2.3 Overlay::SlaEvent

```ruby
# app/models/overlay/sla_event.rb
module Overlay
  class SlaEvent < ApplicationRecord
    self.table_name = 'overlay_sla_events'

    belongs_to :applied_sla, class_name: 'Overlay::AppliedSla'
    belongs_to :account

    enum event_type: {
      frt_met: 0, frt_breached: 1,
      nrt_met: 2, nrt_breached: 3,
      rt_met: 4, rt_breached: 5,
      paused: 6, resumed: 7
    }
  end
end
```

### 2.4 Overlay::BusinessHoursConfig

```ruby
# app/models/overlay/business_hours_config.rb
module Overlay
  class BusinessHoursConfig < ApplicationRecord
    self.table_name = 'overlay_business_hours_configs'

    belongs_to :account
    has_many :sla_policies, class_name: 'Overlay::SlaPolicy', dependent: :nullify

    validates :name, presence: true, uniqueness: { scope: :account_id }
    validates :timezone, presence: true, inclusion: { in: TZInfo::Timezone.all_identifiers }
    validates :schedule, presence: true
    validate :schedule_format

    def open_on?(date)
      return false if holidays.include?(date)

      day_config = schedule[date.wday.to_s]
      day_config.present?
    end

    def open_at?(time)
      date = time.in_time_zone(timezone).to_date
      return false unless open_on?(date)

      day_config = schedule[time.in_time_zone(timezone).wday.to_s]
      return false unless day_config

      open_time = Time.zone.parse("#{date} #{day_config['open']}").in_time_zone(timezone)
      close_time = Time.zone.parse("#{date} #{day_config['close']}").in_time_zone(timezone)
      time.between?(open_time, close_time)
    end

    private

    def schedule_format
      unless schedule.is_a?(Hash) && schedule.keys.all? { |k| ('0'..'6').include?(k) }
        errors.add(:schedule, 'must be a hash with keys 0-6 (day of week)')
      end
    end
  end
end
```

---

## 3. Service Layer

### 3.1 Sla::AttachService (called on conversation creation)

```ruby
# app/services/overlay/sla/attach_service.rb
module Overlay
  module Sla
    class AttachService
      def initialize(conversation)
        @conversation = conversation
        @account = conversation.account
      end

      def perform
        policy = Overlay::SlaPolicy.where(account: @account).matching_policy_for(@conversation)
        return unless policy

        applied_sla = Overlay::AppliedSla.create!(
          conversation: @conversation,
          sla_policy: policy,
          account: @account,
          sla_status: :active,
          frt_due_at: calculate_due_at(policy.first_response_time_threshold, policy),
          rt_due_at: calculate_due_at(policy.resolution_time_threshold, policy)
        )

        applied_sla
      end

      private

      def calculate_due_at(threshold_seconds, policy)
        return nil unless threshold_seconds

        if policy.business_hours_config.present?
          BusinessTimeCalculator.new(policy.business_hours_config)
                                .add_business_seconds(Time.current, threshold_seconds)
        else
          Time.current + threshold_seconds
        end
      end
    end
  end
end
```

### 3.2 Sla::EvaluateAppliedSlasService (called by cron job)

```ruby
# app/services/overlay/sla/evaluate_applied_slas_service.rb
module Overlay
  module Sla
    class EvaluateAppliedSlasService
      def perform
        evaluate_frt_breaches
        evaluate_nrt_breaches
        evaluate_rt_breaches
      end

      private

      def evaluate_frt_breaches
        Overlay::AppliedSla.breachable.with_pending_frt
          .where('frt_due_at <= ?', Time.current)
          .find_each do |applied_sla|
            record_breach(applied_sla, :frt_breached)
          end
      end

      def evaluate_nrt_breaches
        Overlay::AppliedSla.breachable
          .where(nrt_met_at: nil)
          .where.not(nrt_due_at: nil)
          .where('nrt_due_at <= ?', Time.current)
          .find_each do |applied_sla|
            record_breach(applied_sla, :nrt_breached)
          end
      end

      def evaluate_rt_breaches
        Overlay::AppliedSla.breachable.with_pending_rt
          .where('rt_due_at <= ?', Time.current)
          .find_each do |applied_sla|
            record_breach(applied_sla, :rt_breached)
            applied_sla.update!(sla_status: :missed)
          end
      end

      def record_breach(applied_sla, event_type)
        # Idempotency: skip if this breach event already exists
        return if applied_sla.sla_events.exists?(event_type: event_type)

        applied_sla.sla_events.create!(
          event_type: event_type,
          account: applied_sla.account,
          meta: {
            due_at: applied_sla.send("#{event_type.to_s.sub('_breached', '')}_due_at"),
            breached_at: Time.current,
            conversation_id: applied_sla.conversation_id
          }
        )

        # Fire webhook for external integrations
        WebhookDispatchService.new(
          applied_sla.account,
          "sla.#{event_type}",
          applied_sla_payload(applied_sla)
        ).perform
      end

      def applied_sla_payload(applied_sla)
        {
          applied_sla_id: applied_sla.id,
          conversation_id: applied_sla.conversation_id,
          sla_policy_name: applied_sla.sla_policy.name,
          event_type: applied_sla.sla_events.last&.event_type,
          breached_at: Time.current.iso8601
        }
      end
    end
  end
end
```

### 3.3 BusinessTimeCalculator

```ruby
# app/services/overlay/sla/business_time_calculator.rb
module Overlay
  module Sla
    class BusinessTimeCalculator
      # Calculates deadline by adding business seconds to a start time,
      # respecting business hours schedule and holidays.

      def initialize(business_hours_config)
        @config = business_hours_config
        @tz = ActiveSupport::TimeZone[@config.timezone]
      end

      # Add `seconds` of business time to `start_time`, returning the deadline.
      #
      # Algorithm:
      # 1. If start_time is outside business hours, advance to next open time
      # 2. Calculate remaining seconds in current business day
      # 3. If threshold fits within today, return start_time + threshold
      # 4. Otherwise, subtract today's remaining time, advance to next business day, repeat
      #
      # Handles: weekends, holidays, DST transitions, midnight boundaries
      def add_business_seconds(start_time, seconds)
        current = start_time.in_time_zone(@tz)
        remaining = seconds

        # Step 1: advance to business hours if currently outside
        current = advance_to_next_open(current) unless during_business_hours?(current)

        # Step 2: walk through business days
        max_iterations = 365 # safety valve — no SLA should span a year
        max_iterations.times do
          today_remaining = seconds_until_close(current)

          if remaining <= today_remaining
            return current + remaining.seconds
          end

          remaining -= today_remaining
          current = advance_to_next_open(next_day_start(current))
        end

        # Should never reach here
        raise "BusinessTimeCalculator: exceeded #{max_iterations} iterations"
      end

      # Subtract business time: how many business seconds elapsed between two times
      def business_seconds_between(start_time, end_time)
        from = start_time.in_time_zone(@tz)
        to = end_time.in_time_zone(@tz)
        return 0 if to <= from

        total = 0
        current = from

        current = advance_to_next_open(current) unless during_business_hours?(current)

        365.times do
          break if current >= to

          close_today = close_time_for(current.to_date)
          if to <= close_today
            total += (to - current).to_i
            break
          else
            total += (close_today - current).to_i
            current = advance_to_next_open(next_day_start(current))
          end
        end

        total
      end

      private

      def during_business_hours?(time)
        @config.open_at?(time)
      end

      def advance_to_next_open(time)
        current = time
        365.times do
          day_config = @config.schedule[current.to_date.wday.to_s]
          if day_config.present? && !@config.holidays.include?(current.to_date)
            open_time = @tz.parse("#{current.to_date} #{day_config['open']}")
            return [current, open_time].max if current < close_time_for(current.to_date)
            # Past close time, advance to next day
          end
          current = next_day_start(current)
        end
        raise 'BusinessTimeCalculator: no open business day found within 365 days'
      end

      def seconds_until_close(time)
        close = close_time_for(time.to_date)
        [(close - time).to_i, 0].max
      end

      def close_time_for(date)
        day_config = @config.schedule[date.wday.to_s]
        return date.beginning_of_day if day_config.nil?
        @tz.parse("#{date} #{day_config['close']}")
      end

      def next_day_start(time)
        (time.to_date + 1.day).beginning_of_day.in_time_zone(@tz)
      end
    end
  end
end
```

### 3.4 Sla::PauseResumeService

```ruby
# app/services/overlay/sla/pause_resume_service.rb
module Overlay
  module Sla
    class PauseResumeService
      def initialize(conversation)
        @conversation = conversation
        @applied_sla = conversation.overlay_applied_sla
      end

      def pause!
        return unless @applied_sla&.active?
        return if @applied_sla.paused?

        @applied_sla.update!(paused_at: Time.current)
        @applied_sla.sla_events.create!(
          event_type: :paused,
          account: @applied_sla.account,
          meta: { reason: @conversation.status }
        )
      end

      def resume!
        return unless @applied_sla&.active?
        return unless @applied_sla.paused?

        paused_seconds = (Time.current - @applied_sla.paused_at).to_i
        new_paused_total = @applied_sla.paused_duration_seconds + paused_seconds

        # Shift all pending due_at deadlines forward by paused duration
        updates = { paused_at: nil, paused_duration_seconds: new_paused_total }
        updates[:frt_due_at] = @applied_sla.frt_due_at + paused_seconds if @applied_sla.frt_due_at && @applied_sla.frt_met_at.nil?
        updates[:nrt_due_at] = @applied_sla.nrt_due_at + paused_seconds if @applied_sla.nrt_due_at && @applied_sla.nrt_met_at.nil?
        updates[:rt_due_at]  = @applied_sla.rt_due_at + paused_seconds  if @applied_sla.rt_due_at && @applied_sla.rt_met_at.nil?

        @applied_sla.update!(updates)
        @applied_sla.sla_events.create!(
          event_type: :resumed,
          account: @applied_sla.account,
          meta: { paused_seconds: paused_seconds, total_paused: new_paused_total }
        )
      end
    end
  end
end
```

### 3.5 Sla::FirstReplyDetector

```ruby
# app/services/overlay/sla/first_reply_detector.rb
module Overlay
  module Sla
    class FirstReplyDetector
      def initialize(message)
        @message = message
        @conversation = message.conversation
      end

      def perform
        return unless @message.outgoing?
        return unless @message.message_type == 'outgoing'  # not a system message

        applied_sla = @conversation.overlay_applied_sla
        return unless applied_sla&.active?

        # First response time
        if applied_sla.frt_met_at.nil? && applied_sla.frt_due_at.present?
          applied_sla.update!(frt_met_at: @message.created_at)
          event_type = @message.created_at <= applied_sla.frt_due_at ? :frt_met : :frt_breached
          applied_sla.sla_events.create!(event_type: event_type, account: applied_sla.account)
        end

        # Next response time (recalculate on every outgoing message)
        if applied_sla.sla_policy.next_response_time_threshold.present?
          applied_sla.update!(
            nrt_met_at: @message.created_at,
            nrt_due_at: nil  # will be recalculated when customer sends next message
          )
        end
      end
    end
  end
end
```

### 3.6 Sla::NextResponseTrigger (on incoming message)

```ruby
# app/services/overlay/sla/next_response_trigger.rb
module Overlay
  module Sla
    class NextResponseTrigger
      def initialize(message)
        @message = message
        @conversation = message.conversation
      end

      def perform
        return unless @message.incoming?

        applied_sla = @conversation.overlay_applied_sla
        return unless applied_sla&.active?
        return unless applied_sla.sla_policy.next_response_time_threshold.present?
        return if applied_sla.paused?

        threshold = applied_sla.sla_policy.next_response_time_threshold
        policy = applied_sla.sla_policy

        due_at = if policy.business_hours_config.present?
                   BusinessTimeCalculator.new(policy.business_hours_config)
                                        .add_business_seconds(Time.current, threshold)
                 else
                   Time.current + threshold
                 end

        applied_sla.update!(nrt_due_at: due_at, nrt_met_at: nil)
      end
    end
  end
end
```

---

## 4. Jobs

### 4.1 Sla::EvaluateAppliedSlasJob

```ruby
# app/jobs/overlay/sla/evaluate_applied_slas_job.rb
module Overlay
  module Sla
    class EvaluateAppliedSlasJob < ApplicationJob
      queue_as :low

      def perform
        Overlay::Sla::EvaluateAppliedSlasService.new.perform
      end
    end
  end
end
```

### 4.2 Sidekiq-cron schedule

```yaml
# config/schedule.yml (or config/sidekiq_cron.yml depending on Chatwoot's setup)
# === COMMUNITY OVERLAY: SLA Evaluation (start) ===
overlay_sla_evaluate:
  cron: "*/5 * * * *"  # every 5 minutes
  class: "Overlay::Sla::EvaluateAppliedSlasJob"
  queue: low
  description: "Evaluate active SLAs for breaches"
# === COMMUNITY OVERLAY: SLA Evaluation (end) ===
```

---

## 5. Listeners / Hooks

### 5.1 Conversation created → attach SLA

```ruby
# app/listeners/overlay/sla_listener.rb
module Overlay
  class SlaListener < BaseListener
    def conversation_created(event)
      conversation = extract_conversation(event)
      Overlay::Sla::AttachService.new(conversation).perform
    end

    def conversation_status_changed(event)
      conversation = extract_conversation(event)

      case conversation.status
      when 'snoozed', 'pending'
        Overlay::Sla::PauseResumeService.new(conversation).pause!
      when 'open'
        Overlay::Sla::PauseResumeService.new(conversation).resume!
      when 'resolved'
        record_resolution(conversation)
      end
    end

    def message_created(event)
      message = extract_message(event)
      Overlay::Sla::FirstReplyDetector.new(message).perform
      Overlay::Sla::NextResponseTrigger.new(message).perform
    end

    private

    def extract_conversation(event)
      event.data[:conversation]
    end

    def extract_message(event)
      event.data[:message]
    end

    def record_resolution(conversation)
      applied_sla = conversation.overlay_applied_sla
      return unless applied_sla&.active?

      applied_sla.update!(rt_met_at: Time.current)
      event_type = Time.current <= applied_sla.rt_due_at ? :rt_met : :rt_breached
      applied_sla.update!(sla_status: event_type == :rt_met ? :hit : :missed)
      applied_sla.sla_events.create!(event_type: event_type, account: applied_sla.account)
    end
  end
end
```

Register in Chatwoot's event subscriber config.

### 5.2 Conversation association

Add to `Conversation` model:

```ruby
# In app/models/conversation.rb
has_one :overlay_applied_sla, class_name: 'Overlay::AppliedSla', dependent: :destroy
```

---

## 6. Controllers

### 6.1 SlaPoliciesController (admin CRUD)

```ruby
# app/controllers/api/v1/accounts/overlay/sla_policies_controller.rb
module Api::V1::Accounts::Overlay
  class SlaPoliciesController < Api::V1::Accounts::BaseController
    before_action :authorize_request

    def index    # GET    /api/v1/accounts/:account_id/overlay/sla_policies
    def show     # GET    /api/v1/accounts/:account_id/overlay/sla_policies/:id
    def create   # POST   /api/v1/accounts/:account_id/overlay/sla_policies
    def update   # PATCH  /api/v1/accounts/:account_id/overlay/sla_policies/:id
    def destroy  # DELETE /api/v1/accounts/:account_id/overlay/sla_policies/:id

    private

    def authorize_request
      authorize Overlay::SlaPolicy
    end
  end
end
```

### 6.2 AppliedSlasController (agent read)

```ruby
# app/controllers/api/v1/accounts/overlay/applied_slas_controller.rb
module Api::V1::Accounts::Overlay
  class AppliedSlasController < Api::V1::Accounts::BaseController
    def show
      # GET /api/v1/accounts/:account_id/overlay/conversations/:conversation_id/applied_sla
      # Returns the applied SLA for a specific conversation
    end

    def index
      # GET /api/v1/accounts/:account_id/overlay/applied_slas
      # Params: ?status=active&breached=true&page=1
      # Returns paginated list of applied SLAs (for SLA report/dashboard)
    end
  end
end
```

### 6.3 BusinessHoursConfigsController

```ruby
# app/controllers/api/v1/accounts/overlay/business_hours_configs_controller.rb
module Api::V1::Accounts::Overlay
  class BusinessHoursConfigsController < Api::V1::Accounts::BaseController
    # CRUD for business hours configurations
    def index    # GET
    def show     # GET
    def create   # POST
    def update   # PATCH
    def destroy  # DELETE
  end
end
```

---

## 7. Routes

```ruby
# config/routes.rb — inside accounts scope
# === COMMUNITY OVERLAY: SLA Engine (start) ===
namespace :overlay do
  resources :sla_policies do
    resources :sla_policy_scopes, only: [:index, :create, :destroy], module: :sla_policies
  end
  resources :business_hours_configs
  resources :applied_slas, only: [:index, :show]
  resources :conversations, only: [] do
    resource :applied_sla, only: [:show], module: :conversations
  end
end
# === COMMUNITY OVERLAY: SLA Engine (end) ===
```

---

## 8. Pundit Policies

```ruby
# app/policies/overlay/sla_policy_policy.rb
module Overlay
  class SlaPolicyPolicy < ApplicationPolicy
    def index?
      @account_user.administrator? || @account_user.has_permission?('sla_manage')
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
  end
end

# app/policies/overlay/applied_sla_policy.rb
module Overlay
  class AppliedSlaPolicy < ApplicationPolicy
    def show?
      true  # any authenticated agent can see SLA status for their conversations
    end
    def index?
      @account_user.administrator? || @account_user.has_permission?('report_read')
    end
  end
end
```

---

## 9. Frontend

### 9.1 Component tree

```
app/javascript/dashboard/components-next/overlay/sla/
  # Settings pages (admin)
  SlaPoliciesIndex.vue            -- list policies with edit/delete/toggle active
  SlaPolicyForm.vue               -- create/edit form (thresholds, scopes, business hours ref)
  BusinessHoursIndex.vue          -- list business hours configs
  BusinessHoursForm.vue           -- create/edit business hours (weekly schedule grid + holidays)
  SlaPolicyScopeEditor.vue        -- inline editor for policy scopes (inbox, team, priority, label)

  # Conversation-level components
  SlaStatusBadge.vue              -- green/yellow/red badge on conversation card in list view
  SlaCountdownTimer.vue           -- live countdown in conversation header
  SlaTimelineWidget.vue           -- timeline showing SLA events for current conversation

  # Report components
  SlaReportDashboard.vue          -- aggregate SLA metrics (% met, avg response time, breach count)
  SlaBreachList.vue               -- list of breached SLAs with links to conversations

  # Shared
  useSlaPolicies.js               -- composable for admin CRUD
  useAppliedSla.js                -- composable for conversation SLA data
  slaHelpers.js                   -- time formatting, color logic (green/yellow/red thresholds)
```

### 9.2 Pinia stores

```
app/javascript/dashboard/store-next/overlay/slaPolicies.js    -- admin policy CRUD
app/javascript/dashboard/store-next/overlay/appliedSlas.js    -- conversation-level SLA data
```

### 9.3 SLA badge color logic

```javascript
// slaHelpers.js
export function slaColor(appliedSla) {
  if (!appliedSla || appliedSla.sla_status === 'hit') return 'green';
  if (appliedSla.sla_status === 'missed') return 'red';

  // Active — check proximity to breach
  const thresholds = ['frt', 'nrt', 'rt'];
  for (const t of thresholds) {
    const dueAt = appliedSla[`${t}_due_at`];
    const metAt = appliedSla[`${t}_met_at`];
    if (dueAt && !metAt) {
      const remaining = new Date(dueAt) - new Date();
      if (remaining <= 0) return 'red';          // breached
      if (remaining <= 900000) return 'yellow';   // <15 min warning
    }
  }
  return 'green';
}
```

### 9.4 Route registrations

```javascript
// Settings → SLA Policies
{
  path: 'overlay-sla-policies',
  name: 'overlay_sla_policies',
  meta: { permissions: ['administrator'] },
  component: () => import('...SLA/SlaPoliciesIndex.vue'),
}

// Settings → Business Hours
{
  path: 'overlay-business-hours',
  name: 'overlay_business_hours',
  meta: { permissions: ['administrator'] },
  component: () => import('...SLA/BusinessHoursIndex.vue'),
}
```

---

## 10. Test Matrix

### 10.1 Model specs

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/models/sla_policy_spec.rb` | Valid policy with FRT threshold saves |
| same | Policy without any threshold rejects |
| same | Policy name unique per account |
| same | matching_policy_for returns highest priority match |
| same | Policy with inbox scope matches only that inbox |
| same | Policy with multiple scopes requires all to match (AND logic) |
| same | Policy without scopes matches all conversations |
| `spec/overlay/models/applied_sla_spec.rb` | One applied SLA per conversation |
| same | frt_breached? returns true when past due |
| same | paused? returns true when paused_at set |
| same | time_remaining_for returns correct seconds |
| `spec/overlay/models/business_hours_config_spec.rb` | Valid schedule saves |
| same | Invalid timezone rejects |
| same | open_on? returns false for holidays |
| same | open_at? respects timezone |

### 10.2 Service specs (CRITICAL — the business-hours math)

| Test file | Test description | Details |
|-----------|-----------------|---------|
| `spec/overlay/services/sla/business_time_calculator_spec.rb` | **Friday 5pm FRT with Mon-Fri 9-6 business hours** | Start: Friday 17:00 IST, FRT threshold: 2 hours. Expected due: Monday 11:00 IST (skip Sat+Sun, 2 hours into Monday). |
| same | **DST spring-forward transition** | Start: Saturday before spring-forward (US/Eastern), threshold: 1 hour. Verify clock skips correctly and deadline is accurate. |
| same | **DST fall-back transition** | Start: Saturday before fall-back, verify no double-counting of the repeated hour. |
| same | **Public holiday in the middle** | Mon-Fri schedule, Wednesday is a holiday. Start: Tuesday 17:00, threshold: 2 hours. Expected due: Thursday 11:00 (skip Wed holiday). |
| same | **Multi-day pause** | Conversation snoozed Friday 16:00, resumed Monday 10:00. Verify paused_duration_seconds = 0 business seconds (all pause was outside business hours). |
| same | **Pause during business hours** | Snoozed Monday 14:00, resumed Monday 16:00. Verify paused_duration = 7200 seconds, all deadlines shift by 2 hours. |
| same | **Midnight boundary** | Start: Monday 23:59, business hours 9-18. Threshold: 1 hour. Expected due: Tuesday 10:00 (advances to next open). |
| same | **24/7 schedule (no business hours config)** | Verify deadline = start + threshold, no business hours adjustment. |
| same | **Start time is before business hours** | Start: Monday 07:00, business hours 9-18. Should advance to 09:00 before counting. |
| same | **Start time is after business hours** | Start: Monday 20:00, business hours 9-18. Should advance to Tuesday 09:00. |
| same | **Very long threshold (>1 week)** | 40 business hours with Mon-Fri 9-18. Should span into next week correctly. |
| same | **business_seconds_between** | Various pairs of times, verify correct elapsed business time. |
| `spec/overlay/services/sla/attach_service_spec.rb` | Attaches SLA on conversation create | Verify AppliedSla record created with correct due_at |
| same | No SLA attached if no matching policy | Verify no AppliedSla created |
| same | Highest priority policy wins | Two matching policies, verify the higher-priority one is attached |
| `spec/overlay/services/sla/evaluate_applied_slas_service_spec.rb` | Breach detection for FRT | Create applied SLA with past frt_due_at, run evaluate, verify SlaEvent created |
| same | Breach idempotency | Run evaluate twice, verify only one SlaEvent |
| same | Paused SLAs are skipped | Paused applied SLA with past due_at, verify no breach event |
| same | Resolution breach marks status as missed | Verify sla_status changes to :missed |
| `spec/overlay/services/sla/pause_resume_service_spec.rb` | Pause sets paused_at | Verify timestamp |
| same | Resume clears paused_at and shifts deadlines | Verify due_at values moved forward |
| same | Resume accumulates paused_duration_seconds | Multiple pause/resume cycles |
| same | Pause on already paused is no-op | Verify no error, no duplicate event |
| same | Resume on non-paused is no-op | Verify no error |
| `spec/overlay/services/sla/first_reply_detector_spec.rb` | Outgoing message marks frt_met_at | Verify timestamp |
| same | System message does not trigger FRT | Verify frt_met_at unchanged |
| same | Second outgoing message does not re-trigger FRT | frt_met_at stays as first response time |

### 10.3 Controller specs

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/controllers/sla_policies_controller_spec.rb` | Admin can CRUD SLA policies |
| same | Agent without sla_manage gets 403 |
| same | Policies scoped to current account |
| `spec/overlay/controllers/applied_slas_controller_spec.rb` | Agent can view applied SLA for their conversation |
| same | Admin can list all applied SLAs with filters |

### 10.4 Listener specs

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/listeners/sla_listener_spec.rb` | conversation_created triggers SLA attach |
| same | conversation snoozed triggers pause |
| same | conversation reopened triggers resume |
| same | conversation resolved triggers resolution recording |
| same | message_created triggers first reply detection |
| same | incoming message triggers next response timer |

### 10.5 Frontend specs (Vitest)

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/frontend/sla/SlaStatusBadge.spec.js` | Green for met, red for breached, yellow for warning |
| `spec/overlay/frontend/sla/SlaCountdownTimer.spec.js` | Countdown updates every second |
| `spec/overlay/frontend/sla/SlaPolicyForm.spec.js` | Validates at least one threshold |
| `spec/overlay/frontend/sla/slaHelpers.spec.js` | Color logic returns correct values |

---

## 11. Edge Cases

1. **Multiple matching policies → highest priority wins.** If two active policies match, the one with the higher `priority` integer is used. If tied, the most recently created one wins.
2. **Conversation reassigned to different inbox.** The SLA policy match was based on the original inbox. We do NOT re-evaluate SLA on reassignment in v1. Document as known behavior.
3. **Conversation priority changed after SLA attached.** Same as above — SLA is attached at creation. Re-evaluation requires explicit admin action or a v2 feature.
4. **Breach during a pause.** If a deadline passes while the SLA is paused, the evaluate job skips it (paused SLAs are excluded from `breachable` scope). When resumed, the deadline shifts forward by the paused duration, so no false breach.
5. **Conversation resolved and then reopened.** If `rt_met_at` is set and the conversation reopens, the SLA stays as `hit`. A new SLA is NOT auto-attached. If the business needs re-evaluation on reopen, that's a v2 feature.
6. **Agent bot responses.** Messages from agent bots count as outgoing for FRT purposes. If this is wrong for Self-Hosted Organization's bot workflow, add a config flag to exclude bot messages.
7. **Timezone changes.** If the business hours config timezone changes, existing applied SLAs with already-calculated deadlines are NOT retroactively recalculated. Only new conversations get the updated timezone.

---

## 12. Upstream Rebase Impact Assessment

**Risk: MEDIUM.**

- **Conversation model** is high-churn. Adding `has_one :overlay_applied_sla` is a single line but the model changes frequently.
- **Listener registration** requires touching Chatwoot's event subscriber config. Rebase may require re-adding the registration.
- **Routes** are in a clearly-marked overlay block — low conflict.
- **Controllers** are in `overlay/` namespace — no conflict.
- **Vue components** are in `components-next/overlay/` — no conflict.
- **Sidekiq cron config** may conflict if upstream adds their own cron jobs. Use a separate config file if possible (`config/overlay_schedule.yml`).

**Rebase action:** After rebase, verify the `has_one :overlay_applied_sla` line is still in Conversation. Verify the listener is still registered. Run the full SLA test suite.

---

## 13. Security Considerations

1. **SLA policy CRUD is admin-only** (or `sla_manage` permission from F2).
2. **Applied SLA data is read-only for agents** — no endpoint to modify SLA state directly.
3. **Breach webhooks should use HMAC signing** — use Chatwoot's existing `WebhookSecretable` pattern.
4. **No PII in SLA events** — meta field contains conversation_id and timestamps, not customer data.
5. **Business hours config contains no sensitive data** — schedule and timezone only.
6. **Rate limiting:** The 5-minute cron job should complete well within 5 minutes. Add a mutex/lock to prevent overlapping runs if the job takes longer than expected.

---

## 14. Definition of Done

- [ ] All 5 migrations run cleanly (sla_policies, sla_policy_scopes, applied_slas, sla_events, business_hours_configs)
- [ ] All 4 models pass validation specs
- [ ] BusinessTimeCalculator passes all 12 business-hours math tests
- [ ] AttachService correctly matches and attaches SLA on conversation create
- [ ] EvaluateAppliedSlasService detects breaches and creates events idempotently
- [ ] PauseResumeService correctly pauses/resumes and shifts deadlines
- [ ] FirstReplyDetector marks FRT on first outgoing message
- [ ] NextResponseTrigger recalculates NRT on incoming messages
- [ ] SlaListener responds to conversation_created, status_changed, message_created
- [ ] Sidekiq cron job registered and running every 5 minutes
- [ ] SlaPoliciesController CRUD works for admin
- [ ] AppliedSlasController returns SLA data for conversations
- [ ] Pundit policies enforce admin-only for policy management
- [ ] Vue SlaPoliciesIndex + form renders in Settings
- [ ] Vue SlaStatusBadge shows green/yellow/red on conversation cards
- [ ] Vue SlaCountdownTimer counts down in conversation header
- [ ] Vitest frontend specs pass
- [ ] **MANDATORY: DST transition test passes (both spring-forward and fall-back)**
- [ ] **MANDATORY: Friday 5pm → Monday breach test passes**
- [ ] **MANDATORY: Holiday skipping test passes**
- [ ] **MANDATORY: Multi-pause/resume cycle test passes**
- [ ] Breach idempotency verified (no duplicate events)
- [ ] Webhook fires on breach with correct payload
- [ ] Mohan has reviewed BusinessTimeCalculator logic end-to-end
- [ ] `OVERLAY.md` entry written
