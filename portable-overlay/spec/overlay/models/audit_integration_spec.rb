# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Overlay Audit Log Integration', type: :model do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }

  before do
    # Set the current user so audited picks it up
    Audited.store[:audited_user] = user
  end

  after do
    Audited.store.clear
  end

  # Test 1: Account update creates audit row
  describe 'Account' do
    it 'creates an audit row on update' do
      expect { account.update!(name: 'New Name') }.to change(Audited::Audit, :count).by(1)
    end

    it 'records only tracked fields' do
      account.update!(name: 'New Name')
      audit = account.audits.last
      expect(audit.audited_changes).to include('name')
    end
  end

  # Test 2: AccountUser role change is audited
  describe 'AccountUser' do
    let(:account_user) { create(:account_user, account: account, user: user) }

    it 'audits role changes' do
      account_user.update!(role: :administrator)
      audit = account_user.audits.last
      expect(audit.audited_changes).to include('role')
    end

    it 'associates the audit with the account' do
      account_user.update!(role: :administrator)
      audit = account_user.audits.last
      expect(audit.associated).to eq(account)
    end
  end

  # Test 3: User password change is NOT audited
  describe 'User' do
    it 'does not audit encrypted_password changes' do
      user.update!(password: 'newpassword123!', password_confirmation: 'newpassword123!')
      audit = user.audits.last
      next unless audit # no audit created means password is excluded, which is correct

      expect(audit.audited_changes.keys).not_to include('encrypted_password')
      expect(audit.audited_changes.keys).not_to include('password_digest')
      expect(audit.audited_changes.keys).not_to include('tokens')
    end
  end

  # Test 4: Inbox config change records before/after
  describe 'Inbox' do
    let(:inbox) { create(:inbox, account: account, enable_auto_assignment: true) }

    it 'records before/after for config changes' do
      inbox.update!(enable_auto_assignment: false)
      audit = inbox.audits.last
      expect(audit.audited_changes['enable_auto_assignment']).to eq([true, false])
    end

    it 'associates the audit with the account' do
      inbox.update!(name: 'Renamed Inbox')
      audit = inbox.audits.last
      expect(audit.associated).to eq(account)
    end
  end

  # Test 5: InboxMember create is audited with inbox association
  describe 'InboxMember' do
    let(:inbox) { create(:inbox, account: account) }

    it 'audits creation with inbox association' do
      inbox_member = create(:inbox_member, inbox: inbox, user: user)
      audit = inbox_member.audits.last
      expect(audit).to be_present
      expect(audit.associated).to eq(inbox)
    end
  end

  # Test 6: Team name change is audited
  describe 'Team' do
    let(:team) { create(:team, account: account) }

    it 'audits name changes' do
      team.update!(name: 'Renamed Team')
      audit = team.audits.last
      expect(audit.audited_changes).to include('name')
    end

    it 'associates the audit with the account' do
      team.update!(name: 'Renamed Team')
      audit = team.audits.last
      expect(audit.associated).to eq(account)
    end
  end

  # Test 7: Macro actions change is audited
  describe 'Macro' do
    let(:macro) { create(:macro, account: account, created_by: user) }

    it 'audits actions changes' do
      macro.update!(actions: [{ 'action_name' => 'assign_team', 'action_params' => [1] }])
      audit = macro.audits.last
      expect(audit.audited_changes).to include('actions')
    end
  end

  # Test 8: AutomationRule enable/disable is audited
  describe 'AutomationRule' do
    let(:automation_rule) { create(:automation_rule, account: account) }

    it 'audits active field changes' do
      automation_rule.update!(active: !automation_rule.active)
      audit = automation_rule.audits.last
      expect(audit.audited_changes).to include('active')
    end
  end

  # Test 9: AgentBot outgoing_url change is audited
  describe 'AgentBot' do
    let(:agent_bot) { create(:agent_bot, account: account) }

    it 'audits outgoing_url changes' do
      agent_bot.update!(outgoing_url: 'https://new-bot-endpoint.example.com/webhook')
      audit = agent_bot.audits.last
      expect(audit.audited_changes).to include('outgoing_url')
    end
  end

  # Test 10: Webhook url change is audited
  describe 'Webhook' do
    let(:webhook) { create(:webhook, account: account) }

    it 'audits url changes' do
      webhook.update!(url: 'https://new-webhook.example.com/callback')
      audit = webhook.audits.last
      expect(audit.audited_changes).to include('url')
    end
  end

  # Test 11: CannedResponse content change is audited
  describe 'CannedResponse' do
    let(:canned_response) { create(:canned_response, account: account) }

    it 'audits content changes' do
      canned_response.update!(content: 'Updated canned response text')
      audit = canned_response.audits.last
      expect(audit.audited_changes).to include('content')
    end
  end

  # Test 12: CustomAttributeDefinition change is audited
  describe 'CustomAttributeDefinition' do
    let(:custom_attr) { create(:custom_attribute_definition, account: account) }

    it 'audits attribute_display_name changes' do
      custom_attr.update!(attribute_display_name: 'Renamed Attribute')
      audit = custom_attr.audits.last
      expect(audit.audited_changes).to include('attribute_display_name')
    end
  end

  # Test 13: Destroying a model creates audit with action "destroy"
  describe 'Destroy action' do
    let(:team) { create(:team, account: account) }

    it 'creates an audit with action destroy' do
      team.destroy!
      audit = Audited::Audit.where(auditable_type: 'Team', auditable_id: team.id).last
      expect(audit.action).to eq('destroy')
    end
  end

  # Test 14: max_audits config limits per-record audit count
  describe 'max_audits limit' do
    let(:team) { create(:team, account: account) }

    it 'limits audit rows to max_audits (50) per record' do
      60.times do |i|
        team.update!(name: "Team iteration #{i}")
      end
      # 1 create + 60 updates = 61, capped to 50
      audit_count = team.audits.count
      expect(audit_count).to be <= 50
    end
  end
end
