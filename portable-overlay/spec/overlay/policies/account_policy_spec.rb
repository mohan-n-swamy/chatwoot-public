# frozen_string_literal: true

require 'rails_helper'

# SECURITY: Security maintainer must review -- tests for Overlay permission retrofit on AccountPolicy
RSpec.describe AccountPolicy, type: :policy do
  let(:account) { create(:account) }

  let(:admin_user) { create(:user) }
  let(:admin_au) { create(:account_user, account: account, user: admin_user, role: :administrator) }

  let(:agent_user) { create(:user) }
  let(:agent_au) { create(:account_user, account: account, user: agent_user, role: :agent) }

  let(:account_manager_role) do
    Overlay::CustomRole.create!(
      name: 'account_manager',
      account: account,
      permissions: %w[account_manage conversation_read]
    )
  end
  let(:account_manager_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: account_manager_role.id)
    au
  end

  let(:other_role) do
    Overlay::CustomRole.create!(
      name: 'other',
      account: account,
      permissions: %w[conversation_read contact_read]
    )
  end
  let(:other_role_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: other_role.id)
    au
  end

  describe '#update?' do
    it 'allows administrator' do
      expect(described_class.new(admin_au, account).update?).to be true
    end

    it 'allows agent with account_manage permission' do
      expect(described_class.new(account_manager_au, account).update?).to be true
    end

    it 'denies agent without custom role' do
      expect(described_class.new(agent_au, account).update?).to be false
    end

    it 'denies agent with different permission' do
      expect(described_class.new(other_role_au, account).update?).to be false
    end
  end
end
