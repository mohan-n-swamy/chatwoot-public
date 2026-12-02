# frozen_string_literal: true

require 'rails_helper'

# SECURITY: Security maintainer must review -- tests for Overlay permission retrofit on AutomationRulePolicy
RSpec.describe AutomationRulePolicy, type: :policy do
  let(:account) { create(:account) }

  let(:admin_au) { create(:account_user, account: account, user: create(:user), role: :administrator) }
  let(:agent_au) { create(:account_user, account: account, user: create(:user), role: :agent) }

  let(:auto_reader_role) do
    Overlay::CustomRole.create!(name: 'auto_reader', account: account, permissions: %w[automation_read conversation_read])
  end
  let(:auto_reader_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: auto_reader_role.id)
    au
  end

  let(:auto_manager_role) do
    Overlay::CustomRole.create!(name: 'auto_manager', account: account, permissions: %w[automation_manage conversation_read])
  end
  let(:auto_manager_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: auto_manager_role.id)
    au
  end

  let(:record) { AutomationRule.new(account: account) }

  describe 'read actions' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).index?).to be true
    end

    it 'allows agent with automation_read' do
      expect(described_class.new({ user: auto_reader_au.user, account: auto_reader_au.account, account_user: auto_reader_au }, record).index?).to be true
    end

    it 'denies agent without automation_read' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).index?).to be false
    end
  end

  describe 'write actions' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).create?).to be true
    end

    it 'allows agent with automation_manage' do
      expect(described_class.new({ user: auto_manager_au.user, account: auto_manager_au.account, account_user: auto_manager_au }, record).create?).to be true
    end

    it 'denies agent with only automation_read' do
      expect(described_class.new({ user: auto_reader_au.user, account: auto_reader_au.account, account_user: auto_reader_au }, record).create?).to be false
    end

    it 'denies agent without any automation permission' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).create?).to be false
    end
  end
end
