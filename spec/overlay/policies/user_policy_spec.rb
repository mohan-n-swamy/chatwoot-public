# frozen_string_literal: true

require 'rails_helper'

# SECURITY: Security maintainer must review -- tests for Overlay permission retrofit on UserPolicy
RSpec.describe UserPolicy, type: :policy do
  let(:account) { create(:account) }

  let(:admin_au) { create(:account_user, account: account, user: create(:user), role: :administrator) }
  let(:agent_au) { create(:account_user, account: account, user: create(:user), role: :agent) }

  let(:account_manager_role) do
    Overlay::CustomRole.create!(name: 'account_manager', account: account, permissions: %w[account_manage conversation_read])
  end
  let(:account_manager_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: account_manager_role.id)
    au
  end

  let(:other_role) do
    Overlay::CustomRole.create!(name: 'other', account: account, permissions: %w[conversation_read contact_read])
  end
  let(:other_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: other_role.id)
    au
  end

  let(:record) { create(:user) }

  describe 'all actions' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).index?).to be true
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).create?).to be true
    end

    it 'allows agent with account_manage' do
      expect(described_class.new({ user: account_manager_au.user, account: account_manager_au.account, account_user: account_manager_au }, record).index?).to be true
      expect(described_class.new({ user: account_manager_au.user, account: account_manager_au.account, account_user: account_manager_au }, record).create?).to be true
    end

    it 'denies default agent' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).index?).to be false
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).create?).to be false
    end

    it 'denies agent with different permission' do
      expect(described_class.new({ user: other_au.user, account: other_au.account, account_user: other_au }, record).create?).to be false
    end
  end
end
