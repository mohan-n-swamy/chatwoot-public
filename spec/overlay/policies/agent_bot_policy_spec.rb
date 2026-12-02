# frozen_string_literal: true

require 'rails_helper'

# SECURITY: Security maintainer must review -- tests for Overlay permission retrofit on AgentBotPolicy
RSpec.describe AgentBotPolicy, type: :policy do
  let(:account) { create(:account) }

  let(:admin_au) { create(:account_user, account: account, user: create(:user), role: :administrator) }
  let(:agent_au) { create(:account_user, account: account, user: create(:user), role: :agent) }

  let(:bot_reader_role) do
    Overlay::CustomRole.create!(name: 'bot_reader', account: account, permissions: %w[agent_bot_read conversation_read])
  end
  let(:bot_reader_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: bot_reader_role.id)
    au
  end

  let(:bot_manager_role) do
    Overlay::CustomRole.create!(name: 'bot_manager', account: account, permissions: %w[agent_bot_manage conversation_read])
  end
  let(:bot_manager_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: bot_manager_role.id)
    au
  end

  let(:record) { create(:agent_bot) }

  describe 'read actions (index?, show?)' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).index?).to be true
    end

    it 'allows agent with agent_bot_read' do
      expect(described_class.new({ user: bot_reader_au.user, account: bot_reader_au.account, account_user: bot_reader_au }, record).index?).to be true
    end

    it 'denies agent without agent_bot_read' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).index?).to be false
    end
  end

  describe 'write actions (create?, update?, destroy?)' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).create?).to be true
    end

    it 'allows agent with agent_bot_manage' do
      expect(described_class.new({ user: bot_manager_au.user, account: bot_manager_au.account, account_user: bot_manager_au }, record).create?).to be true
    end

    it 'denies agent with only agent_bot_read' do
      expect(described_class.new({ user: bot_reader_au.user, account: bot_reader_au.account, account_user: bot_reader_au }, record).create?).to be false
    end

    it 'denies agent without any bot permission' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).create?).to be false
    end
  end
end
