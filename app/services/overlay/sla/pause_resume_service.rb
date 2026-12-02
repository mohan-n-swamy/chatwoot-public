# frozen_string_literal: true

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
