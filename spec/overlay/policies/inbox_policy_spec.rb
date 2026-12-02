# frozen_string_literal: true

require 'rails_helper'

# SECURITY: Security maintainer must review -- tests for Overlay permission retrofit on InboxPolicy
RSpec.describe InboxPolicy, type: :policy do
  let(:account) { create(:account) }

  let(:admin_au) { create(:account_user, account: account, user: create(:user), role: :administrator) }
  let(:agent_au) { create(:account_user, account: account, user: create(:user), role: :agent) }

  let(:inbox_reader_role) do
    Overlay::CustomRole.create!(name: 'inbox_reader', account: account, permissions: %w[inbox_read conversation_read])
  end
  let(:inbox_reader_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: inbox_reader_role.id)
    au
  end

  let(:inbox_manager_role) do
    Overlay::CustomRole.create!(name: 'inbox_manager', account: account, permissions: %w[inbox_read inbox_manage conversation_read])
  end
  let(:inbox_manager_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: inbox_manager_role.id)
    au
  end

  let(:record) { create(:inbox, account: account) }

  describe 'list actions (index?)' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).index?).to be true
    end

    it 'allows agent with inbox_read' do
      expect(described_class.new({ user: inbox_reader_au.user, account: inbox_reader_au.account, account_user: inbox_reader_au }, record).index?).to be true
    end

    it 'denies default agent' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).index?).to be false
    end
  end

  describe 'CRUD actions (create?, update?, destroy?)' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).create?).to be true
    end

    it 'allows agent with inbox_manage' do
      expect(described_class.new({ user: inbox_manager_au.user, account: inbox_manager_au.account, account_user: inbox_manager_au }, record).create?).to be true
    end

    it 'denies agent with only inbox_read' do
      expect(described_class.new({ user: inbox_reader_au.user, account: inbox_reader_au.account, account_user: inbox_reader_au }, record).create?).to be false
    end

    it 'denies default agent' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).create?).to be false
    end
  end
end
