# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::CustomRolePolicy, type: :policy do
  let(:account) { create(:account) }

  let(:admin_user) { create(:user) }
  let(:admin_au) { create(:account_user, account: account, user: admin_user, role: :administrator) }

  let(:agent_user) { create(:user) }
  let(:agent_au) { create(:account_user, account: account, user: agent_user, role: :agent) }

  let(:role_manager_user) { create(:user) }
  let(:role_manager_role) do
    Overlay::CustomRole.create!(
      name: 'role_manager',
      account: account,
      permissions: %w[role_manage conversation_read]
    )
  end
  let(:role_manager_au) do
    au = create(:account_user, account: account, user: role_manager_user, role: :agent)
    au.update!(custom_role_id: role_manager_role.id)
    au
  end

  let(:other_role_user) { create(:user) }
  let(:auditor_role) do
    Overlay::CustomRole.create!(
      name: 'auditor',
      account: account,
      permissions: %w[conversation_read contact_read report_read audit_log_read]
    )
  end
  let(:auditor_au) do
    au = create(:account_user, account: account, user: other_role_user, role: :agent)
    au.update!(custom_role_id: auditor_role.id)
    au
  end

  let(:record) { Overlay::CustomRole.new(account: account) }

  describe '#index?' do
    it 'allows administrator' do
      policy = described_class.new(admin_au, record)
      expect(policy.index?).to be true
    end

    it 'allows agent with role_manage permission' do
      policy = described_class.new(role_manager_au, record)
      expect(policy.index?).to be true
    end

    it 'denies agent without role_manage permission' do
      policy = described_class.new(agent_au, record)
      expect(policy.index?).to be false
    end

    it 'denies agent with different custom role (auditor)' do
      policy = described_class.new(auditor_au, record)
      expect(policy.index?).to be false
    end
  end

  describe '#create?' do
    it 'allows administrator' do
      policy = described_class.new(admin_au, record)
      expect(policy.create?).to be true
    end

    it 'allows agent with role_manage' do
      policy = described_class.new(role_manager_au, record)
      expect(policy.create?).to be true
    end

    it 'denies agent without role_manage' do
      policy = described_class.new(agent_au, record)
      expect(policy.create?).to be false
    end
  end

  describe '#update?' do
    it 'allows administrator' do
      policy = described_class.new(admin_au, record)
      expect(policy.update?).to be true
    end

    it 'denies agent without role_manage' do
      policy = described_class.new(agent_au, record)
      expect(policy.update?).to be false
    end
  end

  describe '#destroy?' do
    it 'allows administrator' do
      policy = described_class.new(admin_au, record)
      expect(policy.destroy?).to be true
    end

    it 'allows agent with role_manage' do
      policy = described_class.new(role_manager_au, record)
      expect(policy.destroy?).to be true
    end

    it 'denies agent without role_manage' do
      policy = described_class.new(agent_au, record)
      expect(policy.destroy?).to be false
    end
  end
end
