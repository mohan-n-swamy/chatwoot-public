# frozen_string_literal: true

require 'rails_helper'

# SECURITY: Security maintainer must review -- tests for Overlay permission retrofit on TeamPolicy
RSpec.describe TeamPolicy, type: :policy do
  let(:account) { create(:account) }

  let(:admin_au) { create(:account_user, account: account, user: create(:user), role: :administrator) }
  let(:agent_au) { create(:account_user, account: account, user: create(:user), role: :agent) }

  let(:team_reader_role) do
    Overlay::CustomRole.create!(name: 'team_reader', account: account, permissions: %w[team_read conversation_read])
  end
  let(:team_reader_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: team_reader_role.id)
    au
  end

  let(:team_manager_role) do
    Overlay::CustomRole.create!(name: 'team_manager', account: account, permissions: %w[team_read team_manage conversation_read])
  end
  let(:team_manager_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: team_manager_role.id)
    au
  end

  let(:record) { create(:team, account: account) }

  describe 'list actions' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).index?).to be true
    end

    it 'allows agent with team_read' do
      expect(described_class.new({ user: team_reader_au.user, account: team_reader_au.account, account_user: team_reader_au }, record).index?).to be true
    end

    it 'denies default agent' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).index?).to be false
    end
  end

  describe 'manage actions' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).create?).to be true
    end

    it 'allows agent with team_manage' do
      expect(described_class.new({ user: team_manager_au.user, account: team_manager_au.account, account_user: team_manager_au }, record).create?).to be true
    end

    it 'denies agent with only team_read' do
      expect(described_class.new({ user: team_reader_au.user, account: team_reader_au.account, account_user: team_reader_au }, record).create?).to be false
    end

    it 'denies default agent' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).create?).to be false
    end
  end
end
