# frozen_string_literal: true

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

        # Fire webhook to all account webhooks subscribed to this event
        payload = {
          event: "sla.#{event_type}",
          applied_sla_id: applied_sla.id,
          conversation_id: applied_sla.conversation_id,
          sla_policy_name: applied_sla.sla_policy.name,
          event_type: event_type,
          breached_at: Time.current.iso8601
        }
        # Only notify webhooks that opted in to this SLA event (M-001). Previously
        # this fired to every account webhook, spamming integrations subscribed to
        # unrelated events.
        event_name = "sla.#{event_type}"
        applied_sla.account.webhooks.each do |webhook|
          next unless webhook.subscriptions&.include?(event_name)

          WebhookJob.perform_later(webhook.url, payload, :account_webhook, secret: webhook.secret)
        end
      end
    end
  end
end
