# frozen_string_literal: true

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
