# frozen_string_literal: true

module Overlay
  module Sla
    class FirstReplyDetector
      def initialize(message)
        @message = message
        @conversation = message.conversation
      end

      def perform
        return unless @message.outgoing?
        return unless @message.message_type == 'outgoing' # not system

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
