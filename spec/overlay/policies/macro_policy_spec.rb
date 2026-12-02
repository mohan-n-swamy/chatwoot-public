# frozen_string_literal: true

require 'rails_helper'

# SECURITY: Security maintainer must review -- tests for Overlay permission retrofit on MacroPolicy
RSpec.describe MacroPolicy, type: :policy do
  let(:account) { create(:account) }

  let(:admin_au) { create(:account_user, account: account, user: create(:user), role: :administrator) }
  let(:agent_au) { create(:account_user, account: account, user: create(:user), role: :agent) }

  let(:macro_reader_role) do
    Overlay::CustomRole.create!(name: 'macro_reader', account: account, permissions: %w[macro_read conversation_read])
  end
  let(:macro_reader_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: macro_reader_role.id)
    au
  end

  let(:macro_manager_role) do
    Overlay::CustomRole.create!(name: 'macro_manager', account: account, permissions: %w[macro_read macro_manage conversation_read])
  end
  let(:macro_manager_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: macro_manager_role.id)
    au
  end

  let(:record) { Macro.new(account: account, created_by: create(:user)) }

  describe 'use/read actions' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).index?).to be true
    end

    it 'allows default agent (macro_read is default)' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).index?).to be true
    end

    it 'allows agent with macro_read via custom role' do
      expect(described_class.new({ user: macro_reader_au.user, account: macro_reader_au.account, account_user: macro_reader_au }, record).index?).to be true
    end
  end

  describe 'CRUD actions' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).create?).to be true
    end

    it 'allows agent with macro_manage' do
      expect(described_class.new({ user: macro_manager_au.user, account: macro_manager_au.account, account_user: macro_manager_au }, record).create?).to be true
    end

    it 'denies agent with only macro_read' do
      expect(described_class.new({ user: macro_reader_au.user, account: macro_reader_au.account, account_user: macro_reader_au }, record).create?).to be false
    end

    it 'denies default agent' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).create?).to be false
    end
  end
end
