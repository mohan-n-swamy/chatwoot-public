# frozen_string_literal: true

require 'rails_helper'

# SECURITY: Security maintainer must review -- tests for Overlay permission retrofit on ConversationPolicy
RSpec.describe ConversationPolicy, type: :policy do
  let(:account) { create(:account) }

  let(:admin_au) { create(:account_user, account: account, user: create(:user), role: :administrator) }
  let(:agent_au) { create(:account_user, account: account, user: create(:user), role: :agent) }

  let(:conv_reader_role) do
    Overlay::CustomRole.create!(name: 'conv_reader', account: account, permissions: %w[conversation_read])
  end
  let(:conv_reader_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: conv_reader_role.id)
    au
  end

  let(:conv_manager_role) do
    Overlay::CustomRole.create!(name: 'conv_manager', account: account, permissions: %w[conversation_read conversation_write conversation_manage])
  end
  let(:conv_manager_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: conv_manager_role.id)
    au
  end

  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  describe 'read actions' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, conversation).index?).to be true
    end

    it 'allows default agent (conversation_read is default)' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, conversation).index?).to be true
    end

    it 'allows agent with conversation_read via custom role' do
      expect(described_class.new({ user: conv_reader_au.user, account: conv_reader_au.account, account_user: conv_reader_au }, conversation).index?).to be true
    end
  end

  describe 'manage actions' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, conversation).update?).to be true
    end

    it 'allows agent with conversation_manage' do
      expect(described_class.new({ user: conv_manager_au.user, account: conv_manager_au.account, account_user: conv_manager_au }, conversation).update?).to be true
    end

    it 'denies agent with only conversation_read (no write/manage)' do
      expect(described_class.new({ user: conv_reader_au.user, account: conv_reader_au.account, account_user: conv_reader_au }, conversation).update?).to be false
    end
  end
end
