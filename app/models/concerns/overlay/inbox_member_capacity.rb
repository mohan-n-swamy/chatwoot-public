# frozen_string_literal: true

module Overlay
  module InboxMemberCapacity
    extend ActiveSupport::Concern

    # Returns the effective max capacity for this inbox member.
    # Priority: per-member override > account default > nil (unlimited).
    def max_capacity
      max_open_conversations || inbox.account.default_agent_capacity
    end

    # Returns true if this member has reached or exceeded their max capacity.
    # Returns false if no capacity limit is set (nil = unlimited).
    def at_capacity?
      return false unless max_capacity

      current_open_count >= max_capacity
    end

    # Counts open + pending conversations assigned to this agent in this inbox.
    # Resolved and snoozed conversations do NOT count toward capacity.
    #
    # When a caller has already loaded counts for every member of the inbox in a
    # single GROUP BY query (see CapacityAwareHandler), it injects that hash via
    # #open_count_cache= so this method is O(1) instead of firing one COUNT per
    # agent (M-003 N+1). Falls back to the per-member query when no cache is set.
    attr_writer :open_count_cache

    def current_open_count
      return @open_count_cache[user_id].to_i if @open_count_cache

      Conversation.where(
        inbox_id: inbox_id,
        assignee_id: user_id,
        status: [:open, :pending]
      ).count
    end

    # Returns the number of additional conversations this agent can take.
    # Returns Float::INFINITY if no capacity limit is set.
    def available_capacity
      return Float::INFINITY unless max_capacity

      [max_capacity - current_open_count, 0].max
    end
  end
end
