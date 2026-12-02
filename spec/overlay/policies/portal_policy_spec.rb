# frozen_string_literal: true

require 'rails_helper'

# SECURITY: Security maintainer must review -- tests for Overlay permission retrofit on PortalPolicy
RSpec.describe PortalPolicy, type: :policy do
  let(:account) { create(:account) }

  let(:admin_au) { create(:account_user, account: account, user: create(:user), role: :administrator) }
  let(:agent_au) { create(:account_user, account: account, user: create(:user), role: :agent) }

  let(:kb_reader_role) do
    Overlay::CustomRole.create!(name: 'kb_reader', account: account, permissions: %w[knowledge_base_read conversation_read])
  end
  let(:kb_reader_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: kb_reader_role.id)
    au
  end

  let(:kb_manager_role) do
    Overlay::CustomRole.create!(name: 'kb_manager', account: account, permissions: %w[knowledge_base_read knowledge_base_manage conversation_read])
  end
  let(:kb_manager_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: kb_manager_role.id)
    au
  end

  let(:record) { Portal.new(account: account) }

  describe 'view actions' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).index?).to be true
    end

    it 'allows agent with knowledge_base_read' do
      expect(described_class.new({ user: kb_reader_au.user, account: kb_reader_au.account, account_user: kb_reader_au }, record).index?).to be true
    end

    it 'denies default agent (no knowledge_base_read in default... wait, it IS in default)' do
      # knowledge_base_read IS a default agent permission
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).index?).to be true
    end
  end

  describe 'manage actions' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).create?).to be true
    end

    it 'allows agent with knowledge_base_manage' do
      expect(described_class.new({ user: kb_manager_au.user, account: kb_manager_au.account, account_user: kb_manager_au }, record).create?).to be true
    end

    it 'denies agent with only knowledge_base_read' do
      expect(described_class.new({ user: kb_reader_au.user, account: kb_reader_au.account, account_user: kb_reader_au }, record).create?).to be false
    end

    it 'denies default agent' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).create?).to be false
    end
  end
end
