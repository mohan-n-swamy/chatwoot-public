# frozen_string_literal: true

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

      local_time = time.in_time_zone(timezone)
      open_time = ActiveSupport::TimeZone[timezone].parse("#{date} #{day_config['open']}")
      close_time = ActiveSupport::TimeZone[timezone].parse("#{date} #{day_config['close']}")
      local_time >= open_time && local_time <= close_time
    end

    private

    def schedule_format
      unless schedule.is_a?(Hash) && schedule.keys.all? { |k| ('0'..'6').include?(k) }
        errors.add(:schedule, 'must be a hash with keys 0-6 (day of week)')
      end
    end
  end
end
