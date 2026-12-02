# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::ScheduledRules::EvaluateService do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:service) { described_class.new }

  # Helper to create a conversation with specific attributes
  def create_convo(attrs = {})
    defaults = { account: account, inbox: inbox, status: :open }
    create(:conversation, defaults.merge(attrs))
  end

  def create_rule(conditions:, actions:, **overrides)
    Overlay::ScheduledRule.create!(
      {
        name: "Rule #{SecureRandom.hex(4)}",
        conditions: conditions,
        actions: actions,
        check_interval_minutes: 5,
        account: account,
        last_evaluated_at: nil
      }.merge(overrides)
    )
  end

  describe 'Freshdesk Supervisor pattern tests' do
    # Test 1: Stale ticket reopen after 48h
    it 'reopens resolved conversations inactive for 48+ hours' do
      convo_72h = create_convo(status: :resolved, last_activity_at: 72.hours.ago)
      convo_24h = create_convo(status: :resolved, last_activity_at: 24.hours.ago)
      convo_96h = create_convo(status: :resolved, last_activity_at: 96.hours.ago)

      create_rule(
        conditions: [
          { 'field' => 'status', 'operator' => 'equal_to', 'value' => 'resolved' },
          { 'field' => 'last_activity_at', 'operator' => 'older_than', 'value' => '48', 'unit' => 'hours' }
        ],
        actions: [
          { 'action_type' => 'change_status', 'value' => 'open' },
          { 'action_type' => 'add_label', 'value' => 'auto-reopened' }
        ]
      )

      service.perform

      expect(convo_72h.reload.status).to eq('open')
      expect(convo_72h.label_list).to include('auto-reopened')
      expect(convo_96h.reload.status).to eq('open')
      expect(convo_96h.label_list).to include('auto-reopened')
      expect(convo_24h.reload.status).to eq('resolved')
      expect(convo_24h.label_list).not_to include('auto-reopened')
    end

    # Test 2: Escalation after 4h no first response
    it 'escalates open conversations with no first reply after 4 hours' do
      escalation_team = create(:team, account: account)
      convo_6h_no_reply = create_convo(
        status: :open,
        created_at: 6.hours.ago,
        first_reply_created_at: nil
      )
      convo_2h_no_reply = create_convo(
        status: :open,
        created_at: 2.hours.ago,
        first_reply_created_at: nil
      )
      convo_6h_with_reply = create_convo(
        status: :open,
        created_at: 6.hours.ago,
        first_reply_created_at: 5.hours.ago
      )

      create_rule(
        conditions: [
          { 'field' => 'status', 'operator' => 'equal_to', 'value' => 'open' },
          { 'field' => 'first_reply_created_at', 'operator' => 'is_not_present' },
          { 'field' => 'created_at', 'operator' => 'older_than', 'value' => '4', 'unit' => 'hours' }
        ],
        actions: [
          { 'action_type' => 'change_priority', 'value' => 'high' },
          { 'action_type' => 'assign_team', 'value' => escalation_team.id.to_s }
        ]
      )

      service.perform

      expect(convo_6h_no_reply.reload.priority).to eq('high')
      expect(convo_6h_no_reply.team_id).to eq(escalation_team.id)
      expect(convo_2h_no_reply.reload.priority).to be_nil
      expect(convo_6h_with_reply.reload.priority).to be_nil
    end

    # Test 3: Auto-reassign unattended after 24h
    it 'unassigns agents from conversations inactive for 24+ hours' do
      agent = create(:user, account: account, role: :agent)
      convo_48h = create_convo(
        status: :open,
        assignee: agent,
        last_activity_at: 48.hours.ago
      )
      convo_12h = create_convo(
        status: :open,
        assignee: agent,
        last_activity_at: 12.hours.ago
      )

      create_rule(
        conditions: [
          { 'field' => 'status', 'operator' => 'equal_to', 'value' => 'open' },
          { 'field' => 'assignee_id', 'operator' => 'is_present' },
          { 'field' => 'last_activity_at', 'operator' => 'older_than', 'value' => '24', 'unit' => 'hours' }
        ],
        actions: [
          { 'action_type' => 'unassign_agent' },
          { 'action_type' => 'add_label', 'value' => 'needs_attention' }
        ]
      )

      service.perform

      expect(convo_48h.reload.assignee).to be_nil
      expect(convo_48h.label_list).to include('needs_attention')
      expect(convo_12h.reload.assignee).to eq(agent)
      expect(convo_12h.label_list).not_to include('needs_attention')
    end

    # Test 4: Label-based VIP routing
    it 'routes VIP-labeled conversations without a team to the VIP team' do
      vip_team = create(:team, account: account)
      other_team = create(:team, account: account)

      convo_vip_no_team = create_convo(label_list: ['vip'])
      convo_vip_with_team = create_convo(label_list: ['vip'], team_id: other_team.id)
      convo_standard = create_convo(label_list: ['standard'])

      create_rule(
        conditions: [
          { 'field' => 'label', 'operator' => 'contains', 'value' => 'vip' },
          { 'field' => 'team_id', 'operator' => 'is_not_present' }
        ],
        actions: [
          { 'action_type' => 'assign_team', 'value' => vip_team.id.to_s }
        ]
      )

      service.perform

      expect(convo_vip_no_team.reload.team_id).to eq(vip_team.id)
      expect(convo_vip_with_team.reload.team_id).to eq(other_team.id)
      expect(convo_standard.reload.team_id).to be_nil
    end

    # Test 5: Non-matching conversations unaffected
    it 'only modifies matching conversations out of a larger set' do
      matching_convos = 3.times.map do
        create_convo(status: :open, priority: :high)
      end
      non_matching_convos = 7.times.map do |i|
        create_convo(
          status: i.even? ? :resolved : :open,
          priority: i.even? ? :high : nil
        )
      end

      create_rule(
        conditions: [
          { 'field' => 'status', 'operator' => 'equal_to', 'value' => 'open' },
          { 'field' => 'priority', 'operator' => 'equal_to', 'value' => 'high' }
        ],
        actions: [
          { 'action_type' => 'add_label', 'value' => 'urgent-follow-up' }
        ]
      )

      service.perform

      matching_convos.each do |c|
        expect(c.reload.label_list).to include('urgent-follow-up')
      end
      non_matching_convos.each do |c|
        expect(c.reload.label_list).not_to include('urgent-follow-up')
      end
    end

    # Test 6: Disabled rule skipped
    it 'does not evaluate disabled rules' do
      convo = create_convo(status: :open)

      create_rule(
        conditions: [
          { 'field' => 'status', 'operator' => 'equal_to', 'value' => 'open' }
        ],
        actions: [
          { 'action_type' => 'add_label', 'value' => 'should-not-appear' }
        ],
        enabled: false
      )

      service.perform

      expect(convo.reload.label_list).not_to include('should-not-appear')
      expect(Overlay::ScheduledRuleExecution.count).to eq(0)
    end

    # Test 7: Rule not due yet skipped
    it 'does not evaluate rules that are not yet due' do
      convo = create_convo(status: :open)

      create_rule(
        conditions: [
          { 'field' => 'status', 'operator' => 'equal_to', 'value' => 'open' }
        ],
        actions: [
          { 'action_type' => 'add_label', 'value' => 'too-soon' }
        ],
        check_interval_minutes: 15,
        last_evaluated_at: 2.minutes.ago
      )

      service.perform

      expect(convo.reload.label_list).not_to include('too-soon')
      expect(Overlay::ScheduledRuleExecution.count).to eq(0)
    end

    # Test 8: Multiple actions execute in order
    it 'applies all actions in sequence to matching conversations' do
      team = create(:team, account: account)
      convo = create_convo(status: :open)

      create_rule(
        conditions: [
          { 'field' => 'status', 'operator' => 'equal_to', 'value' => 'open' }
        ],
        actions: [
          { 'action_type' => 'assign_team', 'value' => team.id.to_s },
          { 'action_type' => 'add_label', 'value' => 'escalated' },
          { 'action_type' => 'change_priority', 'value' => 'urgent' }
        ]
      )

      service.perform

      convo.reload
      expect(convo.team_id).to eq(team.id)
      expect(convo.label_list).to include('escalated')
      expect(convo.priority).to eq('urgent')
    end

    # Test 9: Error in one convo does not stop others
    it 'continues processing remaining conversations when one fails' do
      convo1 = create_convo(status: :open)
      convo2 = create_convo(status: :open)
      convo3 = create_convo(status: :open)

      # Use assign_agent with a non-existent user ID to trigger an error
      create_rule(
        conditions: [
          { 'field' => 'status', 'operator' => 'equal_to', 'value' => 'open' }
        ],
        actions: [
          { 'action_type' => 'add_label', 'value' => 'test' }
        ]
      )

      # Stub the first conversation to raise an error
      allow_any_instance_of(Overlay::ScheduledRules::ActionApplicator).to receive(:perform).and_call_original
      call_count = 0
      allow_any_instance_of(Overlay::ScheduledRules::ActionApplicator).to receive(:perform) do |applicator|
        call_count += 1
        raise StandardError, 'simulated failure' if call_count == 1

        applicator.instance_variable_get(:@conversation)
                  .update!(label_list: applicator.instance_variable_get(:@conversation).label_list + ['test'])
      end

      service.perform

      execution = Overlay::ScheduledRuleExecution.last
      expect(execution.execution_errors).not_to be_empty
      # At least some conversations should have been processed despite the error
      expect(execution.conversations_acted).to be >= 1
    end

    # Test 10: Execution log records results
    it 'creates an execution record with match and action counts' do
      5.times { create_convo(status: :open) }

      create_rule(
        conditions: [
          { 'field' => 'status', 'operator' => 'equal_to', 'value' => 'open' }
        ],
        actions: [
          { 'action_type' => 'add_label', 'value' => 'tested' }
        ]
      )

      service.perform

      execution = Overlay::ScheduledRuleExecution.last
      expect(execution).to be_present
      expect(execution.conversations_matched).to eq(5)
      expect(execution.conversations_acted).to eq(5)
      expect(execution.started_at).to be_present
      expect(execution.finished_at).to be_present
    end
  end
end
