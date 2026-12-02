# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::ScheduledRules::ActionApplicator do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :open) }

  def apply(action)
    described_class.new(conversation, action).perform
  end

  describe 'action types' do
    it 'assign_team sets team_id' do
      team = create(:team, account: account)
      apply({ 'action_type' => 'assign_team', 'value' => team.id.to_s })
      expect(conversation.reload.team_id).to eq(team.id)
    end

    it 'assign_agent sets assignee' do
      agent = create(:user, account: account, role: :agent)
      apply({ 'action_type' => 'assign_agent', 'value' => agent.id.to_s })
      expect(conversation.reload.assignee).to eq(agent)
    end

    it 'unassign_agent removes assignee' do
      agent = create(:user, account: account, role: :agent)
      conversation.update!(assignee: agent)
      apply({ 'action_type' => 'unassign_agent' })
      expect(conversation.reload.assignee).to be_nil
    end

    it 'add_label adds to label_list without duplicates' do
      conversation.update!(label_list: ['existing'])
      apply({ 'action_type' => 'add_label', 'value' => 'new-label' })
      expect(conversation.reload.label_list).to include('new-label')
      expect(conversation.label_list).to include('existing')

      # Apply again -- should not duplicate
      apply({ 'action_type' => 'add_label', 'value' => 'new-label' })
      expect(conversation.reload.label_list.count('new-label')).to eq(1)
    end

    it 'remove_label removes from label_list' do
      conversation.update!(label_list: %w[keep remove-me])
      apply({ 'action_type' => 'remove_label', 'value' => 'remove-me' })
      expect(conversation.reload.label_list).not_to include('remove-me')
      expect(conversation.label_list).to include('keep')
    end

    it 'change_status updates status' do
      apply({ 'action_type' => 'change_status', 'value' => 'resolved' })
      expect(conversation.reload.status).to eq('resolved')
    end

    it 'change_priority updates priority' do
      apply({ 'action_type' => 'change_priority', 'value' => 'high' })
      expect(conversation.reload.priority).to eq('high')
    end

    it 'send_notification fires webhook with interpolated message' do
      stub_request(:post, 'https://hooks.example.com/notify')
        .to_return(status: 200)

      allow(Resolv).to receive(:getaddress).and_return('203.0.113.1')

      apply({
        'action_type' => 'send_notification',
        'value' => {
          'type' => 'webhook',
          'url' => 'https://hooks.example.com/notify',
          'message' => 'Conversation #{{display_id}} is {{status}}'
        }
      })

      expect(WebMock).to have_requested(:post, 'https://hooks.example.com/notify')
        .with { |req|
          body = JSON.parse(req.body)
          body['text'].include?(conversation.display_id.to_s) &&
            body['text'].include?(conversation.status)
        }
    end

    it 'add_note creates activity message' do
      apply({ 'action_type' => 'add_note', 'value' => 'Auto-note from scheduled rule' })
      note = conversation.messages.last
      expect(note).to be_present
      expect(note.content).to eq('Auto-note from scheduled rule')
      expect(note.message_type).to eq('activity')
    end

    it 'send_webhook fires with conversation payload' do
      stub_request(:post, 'https://hooks.example.com/webhook')
        .to_return(status: 200)

      allow(Resolv).to receive(:getaddress).and_return('203.0.113.1')

      apply({
        'action_type' => 'send_webhook',
        'value' => { 'url' => 'https://hooks.example.com/webhook' }
      })

      expect(WebMock).to have_requested(:post, 'https://hooks.example.com/webhook')
        .with { |req|
          body = JSON.parse(req.body)
          body.key?('conversation_id') &&
            body.key?('display_id') &&
            body.key?('status') &&
            body.key?('labels')
        }
    end
  end

  describe 'message interpolation' do
    it 'replaces all template placeholders' do
      agent = create(:user, account: account, role: :agent, name: 'Test Agent')
      create(:inbox_member, inbox: inbox, user: agent)
      team = create(:team, account: account, name: 'Support Team')
      conversation.update_columns(
        assignee_id: agent.id,
        team_id: team.id,
        priority: 'high',
        last_activity_at: Time.current
      )

      fresh_convo = Conversation.includes(:assignee, :team).find(conversation.id)
      applicator = described_class.new(fresh_convo, {})
      result = applicator.send(:interpolate_message,
                               '{{display_id}} {{status}} {{assignee}} {{inbox}} {{team}} {{priority}} {{last_activity}}')

      expect(result).to include(fresh_convo.display_id.to_s)
      expect(result).to include(fresh_convo.status)
      expect(result).to include('Test Agent')
      expect(result).to include(fresh_convo.team.name)
      expect(result).to include('high')
    end
  end

  describe 'security' do
    it 'rejects non-HTTPS webhook URL' do
      expect {
        apply({
          'action_type' => 'send_webhook',
          'value' => { 'url' => 'http://hooks.example.com/webhook' }
        })
      }.to raise_error(RuntimeError, /HTTPS/)
    end

    it 'rejects private IP webhook URL' do
      allow(Resolv).to receive(:getaddress).and_return('192.168.1.1')

      expect {
        apply({
          'action_type' => 'send_webhook',
          'value' => { 'url' => 'https://internal.example.com/webhook' }
        })
      }.to raise_error(RuntimeError, /private network/)
    end
  end
end
