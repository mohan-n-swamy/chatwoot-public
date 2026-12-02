# frozen_string_literal: true

module Overlay
  module AutoAssignment
    # Prepended onto AutoAssignment::AssignmentService (assignment v2 path).
    # When the inbox uses the capacity_aware strategy, agent selection goes
    # through Overlay::AutoAssignment::CapacityAwareHandler instead of the
    # upstream team/rate-limit/round-robin pipeline. The upstream claim lock
    # (claim_and_assign) still guards the actual assignment.
    #
    # Wired in config/initializers/overlay_capacity_assignment.rb.
    module V2CapacitySelection
      def find_available_agent(conversation = nil)
        return super unless inbox.capacity_aware_assignment?

        agent = Overlay::AutoAssignment::CapacityAwareHandler.new(inbox: inbox).find_available_agent
        return agent if agent
        return super if inbox.auto_assignment_config&.dig('fallback_to_round_robin')

        nil # all agents at capacity, no fallback: leave unassigned
      end
    end
  end
end
