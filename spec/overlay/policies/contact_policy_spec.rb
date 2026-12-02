# frozen_string_literal: true

require 'rails_helper'

# SECURITY: Security maintainer must review -- tests for Overlay permission retrofit on ContactPolicy
RSpec.describe ContactPolicy, type: :policy do
  let(:account) { create(:account) }

  let(:admin_au) { create(:account_user, account: account, user: create(:user), role: :administrator) }
  let(:agent_au) { create(:account_user, account: account, user: create(:user), role: :agent) }

  let(:contact_reader_role) do
    Overlay::CustomRole.create!(name: 'contact_reader', account: account, permissions: %w[contact_read conversation_read])
  end
  let(:contact_reader_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: contact_reader_role.id)
    au
  end

  let(:contact_writer_role) do
    Overlay::CustomRole.create!(name: 'contact_writer', account: account, permissions: %w[contact_read contact_write conversation_read])
  end
  let(:contact_writer_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: contact_writer_role.id)
    au
  end

  let(:contact_manager_role) do
    Overlay::CustomRole.create!(name: 'contact_manager', account: account, permissions: %w[contact_read contact_write contact_manage conversation_read])
  end
  let(:contact_manager_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: contact_manager_role.id)
    au
  end

  let(:record) { create(:contact, account: account) }

  describe 'read actions (index?, show?)' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).index?).to be true
    end

    it 'allows agent with contact_read (default agent perm)' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).index?).to be true
    end

    it 'allows agent with contact_read via custom role' do
      expect(described_class.new({ user: contact_reader_au.user, account: contact_reader_au.account, account_user: contact_reader_au }, record).index?).to be true
    end
  end

  describe 'write actions (create?, update?)' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).create?).to be true
    end

    it 'allows agent with contact_write (default agent perm)' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).create?).to be true
    end

    it 'allows agent with contact_write via custom role' do
      expect(described_class.new({ user: contact_writer_au.user, account: contact_writer_au.account, account_user: contact_writer_au }, record).create?).to be true
    end

    it 'denies agent with only contact_read via custom role' do
      expect(described_class.new({ user: contact_reader_au.user, account: contact_reader_au.account, account_user: contact_reader_au }, record).create?).to be false
    end
  end

  describe 'manage actions (destroy?)' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).destroy?).to be true
    end

    it 'allows agent with contact_manage' do
      expect(described_class.new({ user: contact_manager_au.user, account: contact_manager_au.account, account_user: contact_manager_au }, record).destroy?).to be true
    end

    it 'denies agent without contact_manage (even with contact_write)' do
      expect(described_class.new({ user: contact_writer_au.user, account: contact_writer_au.account, account_user: contact_writer_au }, record).destroy?).to be false
    end

    it 'denies default agent' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).destroy?).to be false
    end
  end
end
