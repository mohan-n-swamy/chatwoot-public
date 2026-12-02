# frozen_string_literal: true

# === COMMUNITY OVERLAY: Capacity-Aware Agent Routing ===
#
# Patches InboxMember and Inbox with capacity concerns,
# and prepends the capacity-aware assignment concern to Conversation.
#
# Load order: after ActiveRecord models are loaded (to_prepare).

Rails.application.config.to_prepare do
  # InboxMember gets capacity math helpers (max_capacity, at_capacity?, etc.)
  InboxMember.include(Overlay::InboxMemberCapacity) unless InboxMember.included_modules.include?(Overlay::InboxMemberCapacity)

  # Inbox gets assignment_strategy and capacity_aware_assignment? helpers
  Inbox.include(Overlay::InboxCapacityConfig) unless Inbox.included_modules.include?(Overlay::InboxCapacityConfig)

  # Conversation gets capacity-aware auto_assign_agent override (prepend so super works)
  Conversation.prepend(Overlay::CapacityAutoAssignment) unless Conversation.ancestors.include?(Overlay::CapacityAutoAssignment)
end
