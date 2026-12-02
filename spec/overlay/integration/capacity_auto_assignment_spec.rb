# frozen_string_literal: true

require 'rails_helper'

# Detach-proof spec for the overlay capacity-aware assignment hook (R1).
# v4.14.2 removed Conversation#auto_assign_agent; the overlay selection now
# prepends onto the two upstream selection surfaces. If the prepend wiring in
# config/initializers/overlay_capacity_assignment.rb detaches, or upstream
# moves the selection method again, these examples fail.
RSpec.describe 'Capacity auto-assignment integration', type: :model do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account, enable_auto_assignment: true) }
  let(:agent_a) { create(:user, account: account) }
  let(:agent_b) { create(:user, account: account) }

  let!(:member_a) { create(:inbox_member, inbox: inbox, user: agent_a, max_open_conversations: 5) }
  let!(:member_b) { create(:inbox_member, inbox: inbox, user: agent_b, max_open_conversations: 5) }

  before do
    allow(OnlineStatusTracker).to receive(:get_status).and_return('online')
    allow(OnlineStatusTracker).to receive(:get_available_users)
      .and_return({ agent_a.id.to_s => 'online', agent_b.id.to_s => 'online' })
  end

  describe 'hook wiring (detach guard)' do
    it 'prepends V2CapacitySelection onto AutoAssignment::AssignmentService' do
      expect(AutoAssignment::AssignmentService.ancestors)
        .to include(Overlay::AutoAssignment::V2CapacitySelection)
    end

    it 'prepends LegacyCapacitySelection onto AutoAssignment::AgentAssignmentService' do
      expect(AutoAssignment::AgentAssignmentService.ancestors)
        .to include(Overlay::AutoAssignment::LegacyCapacitySelection)
    end

    it 'overrides a selection method that still exists upstream (v2)' do
      methods = AutoAssignment::AssignmentService.private_instance_methods +
                AutoAssignment::AssignmentService.instance_methods
      expect(methods).to include(:find_available_agent)
    end

    it 'overrides a selection method that still exists upstream (legacy)' do
      expect(AutoAssignment::AgentAssignmentService.instance_methods).to include(:find_assignee)
    end
  end

  describe 'assignment v2 path (AutoAssignment::AssignmentService)' do
    before { account.enable_features!('assignment_v2') }

    context 'when inbox uses capacity_aware strategy' do
      before do
        inbox.update!(auto_assignment_config: { 'assignment_strategy' => 'capacity_aware' })
      end

      it 'assigns the unassigned conversation to the least-loaded agent' do
        create_list(:conversation, 3, inbox: inbox, assignee: agent_a, account: account, status: :open)
        conversation = create(:conversation, inbox: inbox, account: account, status: :open, assignee: nil)

        AutoAssignment::AssignmentService.new(inbox: inbox).perform_bulk_assignment

        expect(conversation.reload.assignee).to eq(agent_b)
      end

      it 'leaves conversations unassigned when all agents are at capacity and no fallback' do
        create_list(:conversation, 5, inbox: inbox, assignee: agent_a, account: account, status: :open)
        create_list(:conversation, 5, inbox: inbox, assignee: agent_b, account: account, status: :open)
        conversation = create(:conversation, inbox: inbox, account: account, status: :open, assignee: nil)

        AutoAssignment::AssignmentService.new(inbox: inbox).perform_bulk_assignment

        expect(conversation.reload.assignee).to be_nil
      end

      it 'falls back to upstream round-robin when all agents are at capacity and fallback is on' do
        inbox.update!(auto_assignment_config: {
                        'assignment_strategy' => 'capacity_aware',
                        'fallback_to_round_robin' => true
                      })
        create_list(:conversation, 5, inbox: inbox, assignee: agent_a, account: account, status: :open)
        create_list(:conversation, 5, inbox: inbox, assignee: agent_b, account: account, status: :open)
        conversation = create(:conversation, inbox: inbox, account: account, status: :open, assignee: nil)

        AutoAssignment::AssignmentService.new(inbox: inbox).perform_bulk_assignment

        expect(conversation.reload.assignee).to be_present
      end
    end

    context 'when inbox uses round_robin strategy' do
      it 'does not engage capacity routing' do
        expect(inbox.capacity_aware_assignment?).to be false
        expect(Overlay::AutoAssignment::CapacityAwareHandler).not_to receive(:new)

        AutoAssignment::AssignmentService.new(inbox: inbox).perform_bulk_assignment
      end
    end
  end

  describe 'legacy path (AutoAssignment::AgentAssignmentService)' do
    context 'when inbox uses capacity_aware strategy' do
      before do
        account.disable_features!('assignment_v2') # default-on since #13764
        inbox.update!(auto_assignment_config: { 'assignment_strategy' => 'capacity_aware' })
      end

      it 'assigns to the least-loaded agent' do
        create_list(:conversation, 3, inbox: inbox, assignee: agent_a, account: account, status: :open)
        conversation = create(:conversation, inbox: inbox, account: account, status: :open, assignee: nil)

        AutoAssignment::AgentAssignmentService.new(
          conversation: conversation, allowed_agent_ids: [agent_a.id, agent_b.id]
        ).perform

        expect(conversation.reload.assignee).to eq(agent_b)
      end

      it 'leaves the conversation unassigned at full capacity with no fallback' do
        create_list(:conversation, 5, inbox: inbox, assignee: agent_a, account: account, status: :open)
        create_list(:conversation, 5, inbox: inbox, assignee: agent_b, account: account, status: :open)
        conversation = create(:conversation, inbox: inbox, account: account, status: :open, assignee: nil)

        AutoAssignment::AgentAssignmentService.new(
          conversation: conversation, allowed_agent_ids: [agent_a.id, agent_b.id]
        ).perform

        expect(conversation.reload.assignee).to be_nil
      end
    end
  end
end
