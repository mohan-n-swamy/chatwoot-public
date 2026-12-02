# frozen_string_literal: true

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
