# frozen_string_literal: true

module Overlay
  module InboxCapacityConfig
    extend ActiveSupport::Concern

    # Returns the assignment strategy from auto_assignment_config JSONB.
    # Defaults to 'round_robin' if not configured.
    def assignment_strategy
      auto_assignment_config&.dig('assignment_strategy') || 'round_robin'
    end

    # Returns true if this inbox uses capacity-aware assignment.
    def capacity_aware_assignment?
      assignment_strategy == 'capacity_aware'
    end
  end
end
