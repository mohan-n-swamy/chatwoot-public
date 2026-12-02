# frozen_string_literal: true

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
