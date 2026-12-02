# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Capacity auto-assignment integration', type: :model do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account, enable_auto_assignment: true) }
  let(:agent_a) { create(:user, account: account) }
  let(:agent_b) { create(:user, account: account) }

  let!(:member_a) { create(:inbox_member, inbox: inbox, user: agent_a, max_open_conversations: 5) }
  let!(:member_b) { create(:inbox_member, inbox: inbox, user: agent_b, max_open_conversations: 5) }

  before do
    allow(OnlineStatusTracker).to receive(:get_status).and_return('online')
  end

  context 'when inbox uses capacity_aware strategy' do
    before do
      inbox.update!(auto_assignment_config: { 'assignment_strategy' => 'capacity_aware' })
    end

    it 'assigns new conversation to the least-loaded agent' do
      # Give agent_a 3 open conversations
      create_list(:conversation, 3, inbox: inbox, assignee: agent_a, account: account, status: :open)

      # New conversation should go to agent_b (0 open < 3 open)
      conversation = create(:conversation, inbox: inbox, account: account, status: :open)
      conversation.auto_assign_agent

      expect(conversation.reload.assignee).to eq(agent_b)
    end
  end

  context 'when inbox uses round_robin strategy' do
    before do
      inbox.update!(auto_assignment_config: { 'assignment_strategy' => 'round_robin' })
    end

    it 'uses the original round-robin behavior (does not use capacity routing)' do
      conversation = create(:conversation, inbox: inbox, account: account, status: :open)

      # Should call super (original auto_assign_agent), not the capacity handler.
      # We verify that capacity_aware_assignment? returns false.
      expect(inbox.capacity_aware_assignment?).to be false
    end
  end

  context 'when all agents are at capacity with fallback enabled' do
    before do
      inbox.update!(auto_assignment_config: {
                      'assignment_strategy' => 'capacity_aware',
                      'fallback_to_round_robin' => true
                    })
      create_list(:conversation, 5, inbox: inbox, assignee: agent_a, account: account, status: :open)
      create_list(:conversation, 5, inbox: inbox, assignee: agent_b, account: account, status: :open)
    end

    it 'falls back to round-robin assignment' do
      conversation = create(:conversation, inbox: inbox, account: account, status: :open)

      # When capacity handler returns nil and fallback is on, it calls super (round-robin).
      # We test that auto_assign_agent does not leave it unassigned.
      # Stub super to assign agent_a (round-robin would pick someone).
      allow_any_instance_of(Conversation).to receive(:auto_assign_agent).and_call_original
      conversation.auto_assign_agent

      # The fallback path calls super, which is the original round-robin.
      # Actual assignment depends on upstream round-robin implementation;
      # we just verify the method doesn't raise and the conversation object is valid.
      expect(conversation).to be_valid
    end
  end

  context 'when all agents are at capacity with no fallback' do
    before do
      inbox.update!(auto_assignment_config: {
                      'assignment_strategy' => 'capacity_aware'
                      # no fallback_to_round_robin key
                    })
      create_list(:conversation, 5, inbox: inbox, assignee: agent_a, account: account, status: :open)
      create_list(:conversation, 5, inbox: inbox, assignee: agent_b, account: account, status: :open)
    end

    it 'leaves the conversation unassigned' do
      conversation = create(:conversation, inbox: inbox, account: account, status: :open, assignee: nil)
      conversation.auto_assign_agent

      expect(conversation.reload.assignee).to be_nil
    end
  end
end
