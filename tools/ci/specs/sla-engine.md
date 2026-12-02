# Spec: SLA Engine (Track C)

**Goal:** Define response-time and resolution-time targets per inbox/priority. Attach them to conversations. Track elapsed time respecting business hours. Emit breach events. Display countdown timers in the agent UI.

**Branch:** `feature/sla-engine` (from `community-overlay`)

**Estimated wall-clock:** 70 hours

**Risk:** CRITICAL -- the most complex overlay feature. Business-hours time-math is where all subtle bugs hide (DST transitions, public holidays, multi-day pauses, midnight boundaries).

**Dependencies:** F1 (audit log) and F2 (custom roles with `sla_manage` permission) should land first.

---

## What you are building

Five database tables. Four models. Six service classes. One Sidekiq cron job. One event listener. Three controllers. Two Pundit policies. Ten+ Vue components. A business-time calculator that correctly handles weekends, holidays, DST transitions, and pauses.

**Do NOT copy any code from `../chatwoot-upstream/enterprise/`.** Read it for reference patterns only.

---

## Data model

### Table 1: `overlay_sla_policies`

```
db/migrate/<timestamp>_overlay_sla_create_sla_policies.rb

overlay_sla_policies
  id                              :bigint       PK
  name                            :string       NOT NULL
  description                     :text
  first_response_time_threshold   :integer                -- seconds (nil = not tracked)
  next_response_time_threshold    :integer                -- seconds (nil = not tracked)
  resolution_time_threshold       :integer                -- seconds (nil = not tracked)
  priority                        :integer       default 0  -- higher number = overrides lower
  active                          :boolean       default true
  business_hours_config_id        :bigint                 -- FK -> overlay_business_hours_configs (nil = 24/7)
  account_id                      :bigint       NOT NULL, FK -> accounts
  created_at                      :datetime     NOT NULL
  updated_at                      :datetime     NOT NULL

Indexes:
  index_overlay_sla_policies_on_account_id              (account_id)
  index_overlay_sla_policies_on_account_id_and_active   (account_id, active)
  index_overlay_sla_policies_on_priority                (priority)
```

### Table 2: `overlay_sla_policy_scopes`

```
db/migrate/<timestamp>_overlay_sla_create_sla_policy_scopes.rb

overlay_sla_policy_scopes
  id             :bigint       PK
  sla_policy_id  :bigint       NOT NULL, FK -> overlay_sla_policies
  scope_type     :string       NOT NULL  -- "inbox", "team", "priority", "label"
  scope_value    :string       NOT NULL  -- the inbox_id, team_id, priority name, label name
  created_at     :datetime     NOT NULL

Indexes:
  index_overlay_sla_policy_scopes_on_sla_policy_id  (sla_policy_id)
```

### Table 3: `overlay_applied_slas`

```
db/migrate/<timestamp>_overlay_sla_create_applied_slas.rb

overlay_applied_slas
  id                      :bigint       PK
  conversation_id         :bigint       NOT NULL, FK -> conversations, UNIQUE
  sla_policy_id           :bigint       NOT NULL, FK -> overlay_sla_policies
  sla_status              :integer      NOT NULL, default 0  -- enum: active(0), hit(1), missed(2)
  frt_due_at              :datetime              -- first response deadline (business-hours adjusted)
  frt_met_at              :datetime              -- when first response happened
  nrt_due_at              :datetime              -- next response deadline (recalculated per incoming msg)
  nrt_met_at              :datetime              -- latest next-response met timestamp
  rt_due_at               :datetime              -- resolution deadline
  rt_met_at               :datetime              -- when resolved
  paused_at               :datetime              -- when SLA timer paused (snooze/pending)
  paused_duration_seconds :integer      default 0 -- cumulative paused seconds
  account_id              :bigint       NOT NULL, FK -> accounts
  created_at              :datetime     NOT NULL
  updated_at              :datetime     NOT NULL

Indexes:
  index_overlay_applied_slas_on_conversation_id  (conversation_id) UNIQUE
  index_overlay_applied_slas_on_sla_policy_id    (sla_policy_id)
  index_overlay_applied_slas_on_account_id       (account_id)
  index_overlay_applied_slas_on_sla_status       (sla_status)
  index_overlay_applied_slas_on_frt_due_at       (frt_due_at) WHERE frt_met_at IS NULL
  index_overlay_applied_slas_on_rt_due_at        (rt_due_at) WHERE rt_met_at IS NULL
```

### Table 4: `overlay_sla_events`

```
db/migrate/<timestamp>_overlay_sla_create_sla_events.rb

overlay_sla_events
  id              :bigint       PK
  applied_sla_id  :bigint       NOT NULL, FK -> overlay_applied_slas
  event_type      :integer      NOT NULL  -- enum below
  meta            :jsonb        default {}
  account_id      :bigint       NOT NULL, FK -> accounts
  created_at      :datetime     NOT NULL

Indexes:
  index_overlay_sla_events_on_applied_sla_id  (applied_sla_id)
  index_overlay_sla_events_on_event_type      (event_type)
  index_overlay_sla_events_on_account_id      (account_id)

event_type enum: frt_met(0), frt_breached(1), nrt_met(2), nrt_breached(3), rt_met(4), rt_breached(5), paused(6), resumed(7)
```

### Table 5: `overlay_business_hours_configs`

```
db/migrate/<timestamp>_overlay_sla_create_business_hours_configs.rb

overlay_business_hours_configs
  id          :bigint       PK
  name        :string       NOT NULL
  timezone    :string       NOT NULL  -- IANA (e.g., "Asia/Kolkata")
  schedule    :jsonb        NOT NULL  -- { "0": null, "1": {"open":"09:00","close":"18:00"}, ... }
                                      -- key = day_of_week (0=Sun), null = closed
  holidays    :date[]       default []  -- dates when office is closed
  account_id  :bigint       NOT NULL, FK -> accounts
  created_at  :datetime     NOT NULL
  updated_at  :datetime     NOT NULL

Indexes:
  index_overlay_bh_configs_on_account_id  (account_id)
```

---

## Models

### `Overlay::SlaPolicy` -- `app/models/overlay/sla_policy.rb`

```ruby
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

    def self.matching_policy_for(conversation)
      active.by_priority.detect { |policy| policy.matches_conversation?(conversation) }
    end

    def matches_conversation?(conversation)
      return true if sla_policy_scopes.empty?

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

### `Overlay::SlaPolicyScope` -- `app/models/overlay/sla_policy_scope.rb`

```ruby
module Overlay
  class SlaPolicyScope < ApplicationRecord
    self.table_name = 'overlay_sla_policy_scopes'

    belongs_to :sla_policy, class_name: 'Overlay::SlaPolicy'

    validates :scope_type, presence: true, inclusion: { in: %w[inbox team priority label] }
    validates :scope_value, presence: true
  end
end
```

### `Overlay::AppliedSla` -- `app/models/overlay/applied_sla.rb`

```ruby
module Overlay
  class AppliedSla < ApplicationRecord
    self.table_name = 'overlay_applied_slas'

    belongs_to :conversation
    belongs_to :sla_policy, class_name: 'Overlay::SlaPolicy'
    belongs_to :account
    has_many :sla_events, class_name: 'Overlay::SlaEvent', dependent: :destroy

    enum sla_status: { active: 0, hit: 1, missed: 2 }

    validates :conversation_id, uniqueness: true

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
      return 0 if met_at

      [(due_at - Time.current).to_i, 0].max
    end
  end
end
```

### `Overlay::SlaEvent` -- `app/models/overlay/sla_event.rb`

```ruby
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

### `Overlay::BusinessHoursConfig` -- `app/models/overlay/business_hours_config.rb`

```ruby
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

**Modify `app/models/conversation.rb`** -- add:
```ruby
has_one :overlay_applied_sla, class_name: 'Overlay::AppliedSla', dependent: :destroy
```

**Modify `app/models/account.rb`** -- add:
```ruby
has_many :overlay_sla_policies, class_name: 'Overlay::SlaPolicy', dependent: :destroy
has_many :overlay_business_hours_configs, class_name: 'Overlay::BusinessHoursConfig', dependent: :destroy
```

---

## Service layer

### Service 1: `Overlay::Sla::BusinessTimeCalculator`

**File: `app/services/overlay/sla/business_time_calculator.rb`**

```ruby
module Overlay
  module Sla
    class BusinessTimeCalculator
      def initialize(business_hours_config)
        @config = business_hours_config
        @tz = ActiveSupport::TimeZone[@config.timezone]
      end

      # Add business seconds to start_time, returning the deadline.
      # Algorithm:
      # 1. If start outside business hours, advance to next open time
      # 2. Calculate remaining seconds in current business day
      # 3. If threshold fits within today, return start + threshold
      # 4. Otherwise, subtract today's remaining, advance to next day, repeat
      def add_business_seconds(start_time, seconds)
        current = start_time.in_time_zone(@tz)
        remaining = seconds

        current = advance_to_next_open(current) unless during_business_hours?(current)

        365.times do
          today_remaining = seconds_until_close(current)
          if remaining <= today_remaining
            return current + remaining.seconds
          end
          remaining -= today_remaining
          current = advance_to_next_open(next_day_start(current))
        end

        raise "BusinessTimeCalculator: exceeded 365 iterations"
      end

      # How many business seconds elapsed between two times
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

### Service 2: `Overlay::Sla::AttachService`

**File: `app/services/overlay/sla/attach_service.rb`**

Called when a conversation is created. Finds the highest-priority matching SLA policy and creates an `AppliedSla` record.

```ruby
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

        Overlay::AppliedSla.create!(
          conversation: @conversation,
          sla_policy: policy,
          account: @account,
          sla_status: :active,
          frt_due_at: calculate_due_at(policy.first_response_time_threshold, policy),
          rt_due_at: calculate_due_at(policy.resolution_time_threshold, policy)
        )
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

### Service 3: `Overlay::Sla::EvaluateAppliedSlasService`

**File: `app/services/overlay/sla/evaluate_applied_slas_service.rb`**

Called by cron job every 5 minutes. Scans for breaches.

```ruby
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
          .find_each { |sla| record_breach(sla, :frt_breached) }
      end

      def evaluate_nrt_breaches
        Overlay::AppliedSla.breachable
          .where(nrt_met_at: nil).where.not(nrt_due_at: nil)
          .where('nrt_due_at <= ?', Time.current)
          .find_each { |sla| record_breach(sla, :nrt_breached) }
      end

      def evaluate_rt_breaches
        Overlay::AppliedSla.breachable.with_pending_rt
          .where('rt_due_at <= ?', Time.current)
          .find_each do |sla|
            record_breach(sla, :rt_breached)
            sla.update!(sla_status: :missed)
          end
      end

      def record_breach(applied_sla, event_type)
        # Idempotency: skip if breach event already exists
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

        # Fire webhook
        WebhookDispatchService.new(
          applied_sla.account,
          "sla.#{event_type}",
          {
            applied_sla_id: applied_sla.id,
            conversation_id: applied_sla.conversation_id,
            sla_policy_name: applied_sla.sla_policy.name,
            event_type: event_type,
            breached_at: Time.current.iso8601
          }
        ).perform
      end
    end
  end
end
```

### Service 4: `Overlay::Sla::PauseResumeService`

**File: `app/services/overlay/sla/pause_resume_service.rb`**

```ruby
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

### Service 5: `Overlay::Sla::FirstReplyDetector`

**File: `app/services/overlay/sla/first_reply_detector.rb`**

```ruby
module Overlay
  module Sla
    class FirstReplyDetector
      def initialize(message)
        @message = message
        @conversation = message.conversation
      end

      def perform
        return unless @message.outgoing?
        return unless @message.message_type == 'outgoing'  # not system

        applied_sla = @conversation.overlay_applied_sla
        return unless applied_sla&.active?

        if applied_sla.frt_met_at.nil? && applied_sla.frt_due_at.present?
          applied_sla.update!(frt_met_at: @message.created_at)
          event_type = @message.created_at <= applied_sla.frt_due_at ? :frt_met : :frt_breached
          applied_sla.sla_events.create!(event_type: event_type, account: applied_sla.account)
        end

        if applied_sla.sla_policy.next_response_time_threshold.present?
          applied_sla.update!(nrt_met_at: @message.created_at, nrt_due_at: nil)
        end
      end
    end
  end
end
```

### Service 6: `Overlay::Sla::NextResponseTrigger`

**File: `app/services/overlay/sla/next_response_trigger.rb`**

```ruby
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

## Job

**File: `app/jobs/overlay/sla/evaluate_applied_slas_job.rb`**

```ruby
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

**Sidekiq cron config** -- add to `config/schedule.yml` (or whatever Chatwoot uses):

```yaml
# === COMMUNITY OVERLAY: SLA Evaluation (start) ===
overlay_sla_evaluate:
  cron: "*/5 * * * *"
  class: "Overlay::Sla::EvaluateAppliedSlasJob"
  queue: low
  description: "Evaluate active SLAs for breaches"
# === COMMUNITY OVERLAY: SLA Evaluation (end) ===
```

---

## Event listener

**File: `app/listeners/overlay/sla_listener.rb`**

```ruby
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

Register in Chatwoot's event subscriber config (check `config/events.rb` or wherever listeners are registered).

---

## Controllers

### Controller 1: `Overlay::SlaPoliciesController`

**File: `app/controllers/api/v1/accounts/overlay/sla_policies_controller.rb`**

Full CRUD. Admin or `sla_manage` permission only.

```ruby
module Api::V1::Accounts::Overlay
  class SlaPoliciesController < Api::V1::Accounts::BaseController
    before_action :authorize_request
    before_action :set_sla_policy, only: [:show, :update, :destroy]

    def index
      @policies = Current.account.overlay_sla_policies.includes(:sla_policy_scopes, :business_hours_config)
      render json: { data: @policies.as_json(include: :sla_policy_scopes) }
    end

    def show
      render json: { data: @sla_policy.as_json(include: :sla_policy_scopes) }
    end

    def create
      @sla_policy = Current.account.overlay_sla_policies.new(sla_policy_params)
      if @sla_policy.save
        render json: { data: @sla_policy.as_json(include: :sla_policy_scopes) }, status: :created
      else
        render json: { errors: @sla_policy.errors }, status: :unprocessable_entity
      end
    end

    def update
      if @sla_policy.update(sla_policy_params)
        render json: { data: @sla_policy.as_json(include: :sla_policy_scopes) }
      else
        render json: { errors: @sla_policy.errors }, status: :unprocessable_entity
      end
    end

    def destroy
      @sla_policy.destroy!
      head :no_content
    end

    private

    def authorize_request
      authorize Overlay::SlaPolicy
    end

    def set_sla_policy
      @sla_policy = Current.account.overlay_sla_policies.find(params[:id])
    end

    def sla_policy_params
      params.require(:sla_policy).permit(
        :name, :description, :first_response_time_threshold,
        :next_response_time_threshold, :resolution_time_threshold,
        :priority, :active, :business_hours_config_id,
        sla_policy_scopes_attributes: [:id, :scope_type, :scope_value, :_destroy]
      )
    end
  end
end
```

### Controller 2: `Overlay::AppliedSlasController`

**File: `app/controllers/api/v1/accounts/overlay/applied_slas_controller.rb`**

Read-only. Any agent can see SLA for their conversations; admin/report_read can list all.

### Controller 3: `Overlay::BusinessHoursConfigsController`

**File: `app/controllers/api/v1/accounts/overlay/business_hours_configs_controller.rb`**

Full CRUD. Admin or `sla_manage` permission.

---

## Routes

```ruby
# config/routes.rb -- inside accounts scope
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

## Pundit policies

**File: `app/policies/overlay/sla_policy_policy.rb`**

```ruby
module Overlay
  class SlaPolicyPolicy < ApplicationPolicy
    def index?
      @account_user.administrator? || @account_user.has_permission?('sla_manage')
    end
    def show?; index?; end
    def create?; index?; end
    def update?; index?; end
    def destroy?; index?; end
  end
end
```

**File: `app/policies/overlay/applied_sla_policy.rb`**

```ruby
module Overlay
  class AppliedSlaPolicy < ApplicationPolicy
    def show?
      true  # any authenticated agent can see SLA status
    end
    def index?
      @account_user.administrator? || @account_user.has_permission?('report_read')
    end
  end
end
```

---

## Frontend

### Vue components to create

```
app/javascript/dashboard/components-next/overlay/sla/
  # Settings (admin)
  SlaPoliciesIndex.vue            -- list policies: name, thresholds, scopes, active toggle
  SlaPolicyForm.vue               -- create/edit: thresholds, scope editor, business hours ref
  BusinessHoursIndex.vue          -- list business hours configs
  BusinessHoursForm.vue           -- weekly schedule grid + holidays date picker
  SlaPolicyScopeEditor.vue        -- inline scope editor (inbox/team/priority/label dropdowns)

  # Conversation-level
  SlaStatusBadge.vue              -- green/yellow/red badge on conversation card
  SlaCountdownTimer.vue           -- live countdown in conversation header
  SlaTimelineWidget.vue           -- timeline of SLA events for current conversation

  # Reports
  SlaReportDashboard.vue          -- aggregate: % met, avg response time, breach count
  SlaBreachList.vue               -- list of breached SLAs with conversation links

  # Shared
  useSlaPolicies.js               -- composable for admin CRUD
  useAppliedSla.js                -- composable for conversation SLA data
  slaHelpers.js                   -- time formatting, color logic
```

### Pinia stores

```
app/javascript/dashboard/store-next/overlay/slaPolicies.js
app/javascript/dashboard/store-next/overlay/appliedSlas.js
```

### SLA badge color logic (in `slaHelpers.js`)

```javascript
export function slaColor(appliedSla) {
  if (!appliedSla || appliedSla.sla_status === 'hit') return 'green';
  if (appliedSla.sla_status === 'missed') return 'red';

  const thresholds = ['frt', 'nrt', 'rt'];
  for (const t of thresholds) {
    const dueAt = appliedSla[`${t}_due_at`];
    const metAt = appliedSla[`${t}_met_at`];
    if (dueAt && !metAt) {
      const remaining = new Date(dueAt) - new Date();
      if (remaining <= 0) return 'red';
      if (remaining <= 900000) return 'yellow';  // <15 min
    }
  }
  return 'green';
}
```

### Route registrations

```javascript
// Settings -> SLA Policies
{
  path: 'overlay-sla-policies',
  name: 'overlay_sla_policies',
  meta: { permissions: ['administrator'] },
  component: () => import('...overlay/sla/SlaPoliciesIndex.vue'),
}

// Settings -> Business Hours
{
  path: 'overlay-business-hours',
  name: 'overlay_business_hours',
  meta: { permissions: ['administrator'] },
  component: () => import('...overlay/sla/BusinessHoursIndex.vue'),
}
```

---

## Implementation order (TDD)

### Phase 1: Gems + migrations

1. Add `gem 'business_time'` and `gem 'sidekiq-cron'` to Gemfile (if not already present).
2. Create all 5 migration files. Run them.

### Phase 2: BusinessTimeCalculator (write tests FIRST -- this is the most critical class)

**Test file: `spec/overlay/services/sla/business_time_calculator_spec.rb`**

All tests use a standard business hours config: Mon-Fri 09:00-18:00, Asia/Kolkata timezone, unless stated otherwise.

| # | Test | Setup | Expected |
|---|------|-------|----------|
| 1 | Friday 5pm FRT, Mon-Fri 9-6 | Start: Friday 17:00 IST, threshold: 7200s (2h) | Due: Monday 11:00 IST (skip Sat+Sun) |
| 2 | DST spring-forward (US/Eastern) | Use US/Eastern timezone, start: Sat before spring-forward, threshold: 3600s | Deadline respects clock jump, no missing hour |
| 3 | DST fall-back (US/Eastern) | Use US/Eastern timezone, start: Sat before fall-back, threshold: 3600s | No double-counting of repeated hour |
| 4 | Public holiday mid-week | Wed is holiday, start: Tue 17:00, threshold: 7200s (2h) | Due: Thu 11:00 (skip Wed) |
| 5 | Multi-day pause outside business hours | Pause Fri 16:00, resume Mon 10:00, Mon-Fri 9-18 | business_seconds_between = 7200 (1h Fri + 1h Mon) -- wait, this is the pause math: paused_at outside biz hours = 0 business seconds paused |
| 6 | Pause during business hours | Start Mon 14:00, end Mon 16:00 | business_seconds_between = 7200 |
| 7 | Midnight boundary | Start: Mon 23:59, biz hours 9-18, threshold: 3600s | Due: Tue 10:00 (advance to next open then add 1h) |
| 8 | 24/7 schedule (no business hours config) | threshold: 3600s | Due = start + 3600s, no adjustment |
| 9 | Start before business hours | Start: Mon 07:00, biz hours 9-18, threshold: 3600s | Due: Mon 10:00 (advance to 09:00, add 1h) |
| 10 | Start after business hours | Start: Mon 20:00, biz hours 9-18, threshold: 3600s | Due: Tue 10:00 (advance to next day 09:00, add 1h) |
| 11 | Very long threshold (>1 week) | 40 business hours, Mon-Fri 9-18 (9h/day) | Spans 4 full days + 4 hours = due at 13:00 on the 5th business day |
| 12 | business_seconds_between -- simple | Mon 10:00 to Mon 14:00 | 14400 seconds |
| 13 | business_seconds_between -- cross-weekend | Fri 17:00 to Mon 10:00 | 3600 (1h Fri) + 3600 (1h Mon) = 7200... actually Fri 17:00-18:00 = 3600, then Mon 09:00-10:00 = 3600 = total 7200 |

### Phase 3: Models (write tests first)

**Test file: `spec/overlay/models/sla_policy_spec.rb`**

| # | Test |
|---|------|
| 1 | Valid policy with FRT threshold saves |
| 2 | Policy without any threshold rejects |
| 3 | Policy name unique per account |
| 4 | matching_policy_for returns highest priority match |
| 5 | Policy with inbox scope matches only that inbox |
| 6 | Policy with multiple scopes requires ALL to match (AND logic) |
| 7 | Policy without scopes matches all conversations |

**Test file: `spec/overlay/models/applied_sla_spec.rb`**

| # | Test |
|---|------|
| 1 | One applied SLA per conversation (uniqueness) |
| 2 | frt_breached? returns true when past due |
| 3 | paused? returns true when paused_at set |
| 4 | time_remaining_for returns correct seconds |
| 5 | time_remaining_for returns 0 when already met |

**Test file: `spec/overlay/models/business_hours_config_spec.rb`**

| # | Test |
|---|------|
| 1 | Valid schedule saves |
| 2 | Invalid timezone rejects |
| 3 | open_on? returns false for holidays |
| 4 | open_on? returns false for days with null in schedule |
| 5 | open_at? respects timezone correctly |

### Phase 4: Services (write tests first)

**Test file: `spec/overlay/services/sla/attach_service_spec.rb`**

| # | Test |
|---|------|
| 1 | Attaches SLA on conversation create with correct due_at |
| 2 | No SLA attached if no matching policy |
| 3 | Highest priority policy wins when two match |
| 4 | Business hours config affects due_at calculation |
| 5 | No business hours config = 24/7 (simple addition) |

**Test file: `spec/overlay/services/sla/evaluate_applied_slas_service_spec.rb`**

| # | Test |
|---|------|
| 1 | FRT breach: past frt_due_at -> creates SlaEvent(frt_breached) |
| 2 | Breach idempotency: run twice -> only one SlaEvent |
| 3 | Paused SLAs are skipped (no breach event) |
| 4 | RT breach marks sla_status as :missed |
| 5 | NRT breach detection works |
| 6 | Webhook fires on breach |

**Test file: `spec/overlay/services/sla/pause_resume_service_spec.rb`**

| # | Test |
|---|------|
| 1 | Pause sets paused_at timestamp |
| 2 | Resume clears paused_at and shifts all pending deadlines forward |
| 3 | Resume accumulates paused_duration_seconds across multiple cycles |
| 4 | Pause on already-paused is no-op (no error, no duplicate event) |
| 5 | Resume on non-paused is no-op |
| 6 | Only pending (unmet) deadlines shift on resume |

**Test file: `spec/overlay/services/sla/first_reply_detector_spec.rb`**

| # | Test |
|---|------|
| 1 | Outgoing message marks frt_met_at |
| 2 | System message does NOT trigger FRT |
| 3 | Second outgoing message does NOT re-trigger FRT (frt_met_at stays) |
| 4 | NRT is cleared (nrt_due_at = nil) on outgoing message |

**Test file: `spec/overlay/services/sla/next_response_trigger_spec.rb`**

| # | Test |
|---|------|
| 1 | Incoming message sets nrt_due_at based on threshold |
| 2 | NRT not set if policy has no next_response_time_threshold |
| 3 | NRT not set if SLA is paused |

### Phase 5: Listener (write tests first)

**Test file: `spec/overlay/listeners/sla_listener_spec.rb`**

| # | Test |
|---|------|
| 1 | conversation_created triggers AttachService |
| 2 | conversation snoozed triggers pause |
| 3 | conversation set to pending triggers pause |
| 4 | conversation reopened triggers resume |
| 5 | conversation resolved records resolution + sets hit/missed |
| 6 | message_created (outgoing) triggers FirstReplyDetector |
| 7 | message_created (incoming) triggers NextResponseTrigger |

### Phase 6: Controllers (write tests first)

**Test file: `spec/overlay/controllers/sla_policies_controller_spec.rb`**

| # | Test |
|---|------|
| 1 | Admin can CRUD SLA policies |
| 2 | Agent without sla_manage gets 403 |
| 3 | Policies scoped to current account |
| 4 | Create validates at least one threshold |

**Test file: `spec/overlay/controllers/applied_slas_controller_spec.rb`**

| # | Test |
|---|------|
| 1 | Agent can view applied SLA for their conversation |
| 2 | Admin can list all applied SLAs with status filter |

### Phase 7: Sidekiq cron registration

Add the cron entry. Verify the job runs every 5 minutes.

### Phase 8: Frontend

Build Vue components, Pinia stores, route registrations, sidebar entries.

**Frontend tests (Vitest):**

| File | Tests |
|------|-------|
| `spec/overlay/frontend/sla/SlaStatusBadge.spec.js` | Green for hit, red for breached/missed, yellow for <15min warning |
| `spec/overlay/frontend/sla/SlaCountdownTimer.spec.js` | Countdown updates every second; shows 0 when breached |
| `spec/overlay/frontend/sla/SlaPolicyForm.spec.js` | Validates at least one threshold; scope editor works |
| `spec/overlay/frontend/sla/slaHelpers.spec.js` | slaColor returns correct values for all states |

---

## Edge cases to handle

1. **Multiple matching policies -> highest priority wins.** If tied, most recently created wins.
2. **Conversation reassigned to different inbox:** SLA is NOT re-evaluated. Attached at creation only. Document as known v1 behavior.
3. **Conversation priority changed after SLA attached:** Same -- no re-evaluation in v1.
4. **Breach during a pause:** Evaluate job skips paused SLAs. On resume, deadlines shift forward. No false breach.
5. **Resolved then reopened:** SLA stays as hit. No auto re-attachment. V2 feature if needed.
6. **Agent bot responses:** Count as outgoing for FRT purposes. Add config flag later if Self-Hosted Organization needs to exclude bot messages.
7. **Timezone changes on business hours config:** Existing applied SLAs are NOT retroactively recalculated. Only new conversations use updated timezone.

---

## What NOT to do

- Do NOT copy from `../chatwoot-upstream/enterprise/app/models/sla_policy.rb` or `enterprise/app/services/sla/`
- Do NOT use `business_time` gem's global config (we use our own `BusinessTimeCalculator` with per-policy configs)
- Do NOT re-evaluate SLA when a conversation is reassigned -- v1 behavior
- Do NOT retroactively recalculate deadlines when business hours config changes
- Do NOT allow agents to modify applied SLA data (read-only endpoints only)
- Do NOT skip the DST transition tests -- they MUST pass
- Do NOT skip breach idempotency -- running evaluate twice must NOT create duplicate events
- Do NOT let the cron job overlap -- add a mutex/lock if job takes >5 minutes

---

## Definition of done checklist

- [ ] All 5 migrations run cleanly
- [ ] All 5 models pass validation specs
- [ ] **MANDATORY: BusinessTimeCalculator passes all 13 business-hours math tests**
- [ ] **MANDATORY: Friday 5pm -> Monday breach test passes**
- [ ] **MANDATORY: DST spring-forward test passes**
- [ ] **MANDATORY: DST fall-back test passes**
- [ ] **MANDATORY: Holiday skipping test passes**
- [ ] **MANDATORY: Multi-pause/resume cycle test passes**
- [ ] AttachService correctly matches and attaches SLA on conversation create
- [ ] EvaluateAppliedSlasService detects breaches idempotently
- [ ] PauseResumeService pauses/resumes and shifts deadlines correctly
- [ ] FirstReplyDetector marks FRT on first outgoing message only
- [ ] NextResponseTrigger recalculates NRT on incoming messages
- [ ] SlaListener responds to conversation_created, status_changed, message_created
- [ ] Sidekiq cron job registered and running every 5 minutes
- [ ] SlaPoliciesController CRUD works for admin
- [ ] AppliedSlasController returns SLA data for conversations
- [ ] BusinessHoursConfigsController CRUD works
- [ ] Pundit policies enforce correct access
- [ ] Breach webhook fires with correct payload
- [ ] Breach idempotency verified
- [ ] Vue SlaPoliciesIndex + form renders in Settings
- [ ] Vue BusinessHoursIndex + form renders in Settings
- [ ] Vue SlaStatusBadge shows green/yellow/red on conversation cards
- [ ] Vue SlaCountdownTimer counts down in conversation header
- [ ] Vitest frontend specs pass
- [ ] Mohan has reviewed BusinessTimeCalculator logic end-to-end
- [ ] `OVERLAY.md` entry written

---

## File inventory

**New files:**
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
- `app/controllers/api/v1/accounts/overlay/applied_slas_controller.rb`
- `app/controllers/api/v1/accounts/overlay/business_hours_configs_controller.rb`
- `app/policies/overlay/sla_policy_policy.rb`
- `app/policies/overlay/applied_sla_policy.rb`
- `app/javascript/dashboard/components-next/overlay/sla/SlaPoliciesIndex.vue`
- `app/javascript/dashboard/components-next/overlay/sla/SlaPolicyForm.vue`
- `app/javascript/dashboard/components-next/overlay/sla/BusinessHoursIndex.vue`
- `app/javascript/dashboard/components-next/overlay/sla/BusinessHoursForm.vue`
- `app/javascript/dashboard/components-next/overlay/sla/SlaPolicyScopeEditor.vue`
- `app/javascript/dashboard/components-next/overlay/sla/SlaStatusBadge.vue`
- `app/javascript/dashboard/components-next/overlay/sla/SlaCountdownTimer.vue`
- `app/javascript/dashboard/components-next/overlay/sla/SlaTimelineWidget.vue`
- `app/javascript/dashboard/components-next/overlay/sla/SlaReportDashboard.vue`
- `app/javascript/dashboard/components-next/overlay/sla/SlaBreachList.vue`
- `app/javascript/dashboard/components-next/overlay/sla/useSlaPolicies.js`
- `app/javascript/dashboard/components-next/overlay/sla/useAppliedSla.js`
- `app/javascript/dashboard/components-next/overlay/sla/slaHelpers.js`
- `app/javascript/dashboard/store-next/overlay/slaPolicies.js`
- `app/javascript/dashboard/store-next/overlay/appliedSlas.js`
- `spec/overlay/models/sla_policy_spec.rb`
- `spec/overlay/models/applied_sla_spec.rb`
- `spec/overlay/models/business_hours_config_spec.rb`
- `spec/overlay/services/sla/business_time_calculator_spec.rb`
- `spec/overlay/services/sla/attach_service_spec.rb`
- `spec/overlay/services/sla/evaluate_applied_slas_service_spec.rb`
- `spec/overlay/services/sla/pause_resume_service_spec.rb`
- `spec/overlay/services/sla/first_reply_detector_spec.rb`
- `spec/overlay/services/sla/next_response_trigger_spec.rb` (added but tests inline in next_response_trigger)
- `spec/overlay/listeners/sla_listener_spec.rb`
- `spec/overlay/controllers/sla_policies_controller_spec.rb`
- `spec/overlay/controllers/applied_slas_controller_spec.rb`
- `spec/overlay/frontend/sla/SlaStatusBadge.spec.js`
- `spec/overlay/frontend/sla/SlaCountdownTimer.spec.js`
- `spec/overlay/frontend/sla/SlaPolicyForm.spec.js`
- `spec/overlay/frontend/sla/slaHelpers.spec.js`

**Modified files:**
- `Gemfile` (add business_time, sidekiq-cron if not present)
- `app/models/conversation.rb` (add `has_one :overlay_applied_sla`)
- `app/models/account.rb` (add `has_many :overlay_sla_policies`, `has_many :overlay_business_hours_configs`)
- `config/routes.rb` (add overlay SLA routes block)
- `config/schedule.yml` (add cron entry)
- Chatwoot event subscriber config (register SlaListener)
- Settings sidebar config (add SLA Policies + Business Hours entries)
- Settings routes children array (register SLA routes)

**Migration files (5):**
- `db/migrate/<timestamp>_overlay_sla_create_sla_policies.rb`
- `db/migrate/<timestamp>_overlay_sla_create_sla_policy_scopes.rb`
- `db/migrate/<timestamp>_overlay_sla_create_applied_slas.rb`
- `db/migrate/<timestamp>_overlay_sla_create_sla_events.rb`
- `db/migrate/<timestamp>_overlay_sla_create_business_hours_configs.rb`
