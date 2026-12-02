# frozen_string_literal: true

module Overlay
  module AutoAssignment
    # Prepended onto AutoAssignment::AgentAssignmentService (legacy path, used
    # when the assignment_v2 feature is off). Mirrors V2CapacitySelection:
    # capacity_aware inboxes pick the least-loaded below-capacity agent via
    # CapacityAwareHandler; nil falls back to upstream round-robin only when
    # fallback_to_round_robin is configured.
    #
    # Wired in config/initializers/overlay_capacity_assignment.rb.
    module LegacyCapacitySelection
      def find_assignee
        inbox = conversation.inbox
        return super unless inbox.capacity_aware_assignment?

        agent = Overlay::AutoAssignment::CapacityAwareHandler.new(inbox: inbox).find_available_agent
        return agent if agent
        return super if inbox.auto_assignment_config&.dig('fallback_to_round_robin')

        nil
      end
    end
  end
end
