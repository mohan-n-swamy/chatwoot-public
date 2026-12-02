# frozen_string_literal: true

module Overlay
  module AutoAssignment
    class CapacityAwareHandler
      attr_reader :inbox, :account

      def initialize(inbox:)
        @inbox = inbox
        @account = inbox.account
      end

      # Returns the User to assign, or nil if no agent is available.
      #
      # Algorithm:
      # 1. Get all inbox members who are online or busy (not offline)
      # 2. Filter to those below their max_open_conversations capacity
      # 3. Pick the one with the fewest current open conversations
      # 4. Tie-break by lowest InboxMember id (earliest added = round-robin proxy)
      # 5. If no one is below capacity, return nil
      def find_available_agent
        available = inbox_members_below_capacity
        return nil if available.empty?

        best = available.min_by { |m| [m.current_open_count, m.id] }
        best&.user
      end

      # Preloaded {user_id => open_count} for every member of this inbox, computed in
      # one GROUP BY query and injected into each member so capacity checks don't fire
      # a COUNT per agent (M-003 N+1). Memoized for the lifetime of the handler.
      def open_counts
        @open_counts ||= Conversation.where(inbox_id: inbox.id, status: [:open, :pending])
                                     .group(:assignee_id).count
      end

      # Returns capacity stats for all agents in the inbox (for admin dashboard).
      def capacity_report
        members_with_counts(inbox.inbox_members.includes(:user)).map do |member|
          {
            user_id: member.user_id,
            user_name: member.user.name,
            max_capacity: member.max_capacity,
            current_open: member.current_open_count,
            available: member.available_capacity,
            at_capacity: member.at_capacity?,
            online: agent_online?(member.user_id)
          }
        end
      end

      private

      def inbox_members_below_capacity
        members_with_counts(inbox.inbox_members.includes(:user)).select do |member|
          agent_online?(member.user_id) && !member.at_capacity?
        end
      end

      # Inject the preloaded open-count cache into each member so current_open_count /
      # at_capacity? are O(1) instead of one COUNT query per agent.
      def members_with_counts(members)
        members.each { |member| member.open_count_cache = open_counts }
      end

      def agent_online?(user_id)
        status = OnlineStatusTracker.get_status(account.id, user_id)
        %w[online busy].include?(status)
      end
    end
  end
end
