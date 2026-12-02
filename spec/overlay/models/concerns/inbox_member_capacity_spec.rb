# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::InboxMemberCapacity, type: :model do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:user) { create(:user, account: account) }
  let(:inbox_member) { create(:inbox_member, inbox: inbox, user: user) }

  describe '#max_capacity' do
    context 'when per-member max_open_conversations is set' do
      before { inbox_member.update!(max_open_conversations: 10) }

      it 'returns the per-member value' do
        expect(inbox_member.max_capacity).to eq(10)
      end
    end

    context 'when per-member value is nil but account default is set' do
      before do
        inbox_member.update!(max_open_conversations: nil)
        account.update!(default_agent_capacity: 15)
      end

      it 'falls back to the account default' do
        expect(inbox_member.max_capacity).to eq(15)
      end
    end

    context 'when both are nil' do
      before do
        inbox_member.update!(max_open_conversations: nil)
        account.update!(default_agent_capacity: nil)
      end

      it 'returns nil (no limit enforced)' do
        expect(inbox_member.max_capacity).to be_nil
      end
    end
  end

  describe '#at_capacity?' do
    context 'when at the limit' do
      before { inbox_member.update!(max_open_conversations: 10) }

      it 'returns true when current_open_count equals max' do
        create_list(:conversation, 10, inbox: inbox, assignee: user, account: account, status: :open)
        expect(inbox_member.at_capacity?).to be true
      end
    end

    context 'when below the limit' do
      before { inbox_member.update!(max_open_conversations: 10) }

      it 'returns false when current_open_count is below max' do
        create_list(:conversation, 7, inbox: inbox, assignee: user, account: account, status: :open)
        expect(inbox_member.at_capacity?).to be false
      end
    end

    context 'when no limit is set' do
      before do
        inbox_member.update!(max_open_conversations: nil)
        account.update!(default_agent_capacity: nil)
      end

      it 'returns false (unlimited)' do
        create_list(:conversation, 100, inbox: inbox, assignee: user, account: account, status: :open)
        expect(inbox_member.at_capacity?).to be false
      end
    end
  end

  describe '#current_open_count' do
    it 'counts only open and pending conversations' do
      create_list(:conversation, 3, inbox: inbox, assignee: user, account: account, status: :open)
      create_list(:conversation, 2, inbox: inbox, assignee: user, account: account, status: :pending)
      create_list(:conversation, 4, inbox: inbox, assignee: user, account: account, status: :resolved)
      create_list(:conversation, 1, inbox: inbox, assignee: user, account: account, status: :snoozed)

      expect(inbox_member.current_open_count).to eq(5)
    end

    # G-guard for the M-003 N+1 fix: when a caller (CapacityAwareHandler) preloads
    # counts in one GROUP BY and injects them via open_count_cache=, the cached value
    # must be used instead of firing a per-member COUNT.
    context 'when an open_count_cache is injected' do
      it 'returns the cached value instead of querying' do
        # No conversations exist, so a query would return 0; getting 7 proves the cache is used.
        inbox_member.open_count_cache = { user.id => 7 }
        expect(inbox_member.current_open_count).to eq(7)
      end

      it 'returns 0 when the user is absent from the cache (no open conversations)' do
        inbox_member.open_count_cache = { (user.id + 999) => 4 }
        expect(inbox_member.current_open_count).to eq(0)
      end
    end
  end

  describe '#available_capacity' do
    context 'when capacity limit is set' do
      before { inbox_member.update!(max_open_conversations: 10) }

      it 'returns the correct remainder' do
        create_list(:conversation, 7, inbox: inbox, assignee: user, account: account, status: :open)
        expect(inbox_member.available_capacity).to eq(3)
      end

      it 'returns zero when at capacity' do
        create_list(:conversation, 10, inbox: inbox, assignee: user, account: account, status: :open)
        expect(inbox_member.available_capacity).to eq(0)
      end

      it 'returns zero when over capacity (manual assignment pushed over)' do
        create_list(:conversation, 12, inbox: inbox, assignee: user, account: account, status: :open)
        expect(inbox_member.available_capacity).to eq(0)
      end
    end

    context 'when no limit is set' do
      before do
        inbox_member.update!(max_open_conversations: nil)
        account.update!(default_agent_capacity: nil)
      end

      it 'returns Infinity' do
        expect(inbox_member.available_capacity).to eq(Float::INFINITY)
      end
    end
  end
end
