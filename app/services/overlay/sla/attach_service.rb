# frozen_string_literal: true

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
