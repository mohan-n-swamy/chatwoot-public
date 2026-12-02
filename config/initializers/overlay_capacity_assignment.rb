# frozen_string_literal: true

# === COMMUNITY OVERLAY: capacity-aware auto-assignment ===
# v4.14.2 rewrote auto-assignment: Conversation#auto_assign_agent is gone.
# The two selection surfaces are now:
#   - AutoAssignment::AssignmentService#find_available_agent  (assignment v2)
#   - AutoAssignment::AgentAssignmentService#find_assignee    (legacy path)
# Both get the overlay capacity-aware selection prepended here. This mirrors
# upstream's own enterprise hook point (prepend_mod_with on AssignmentService)
# without touching upstream files.
Rails.application.config.to_prepare do
  AutoAssignment::AssignmentService.prepend(Overlay::AutoAssignment::V2CapacitySelection)
  AutoAssignment::AgentAssignmentService.prepend(Overlay::AutoAssignment::LegacyCapacitySelection)
end
