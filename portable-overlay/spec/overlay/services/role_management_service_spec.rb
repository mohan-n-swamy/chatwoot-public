# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::RoleManagementService do
  let(:account) { create(:account) }
  let(:other_account) { create(:account) }

  let(:agent_user) { create(:user) }
  let!(:agent_au) { create(:account_user, account: account, user: agent_user, role: :agent) }

  let(:admin_user) { create(:user) }
  let!(:admin_au) { create(:account_user, account: account, user: admin_user, role: :administrator) }

  let!(:billing_role) do
    Overlay::CustomRole.create!(
      name: 'billing_only',
      account: account,
      permissions: %w[conversation_read contact_read report_read billing_manage]
    )
  end

  describe '.assign_role' do
    it 'assigns a custom role to an agent' do
      result = described_class.assign_role(
        user: agent_user, role_name: 'billing_only', account: account
      )
      expect(result.custom_role_id).to eq(billing_role.id)
      expect(agent_au.reload.custom_role_id).to eq(billing_role.id)
    end

    it 'raises ArgumentError when assigning to an administrator' do
      expect do
        described_class.assign_role(
          user: admin_user, role_name: 'billing_only', account: account
        )
      end.to raise_error(ArgumentError, /Cannot assign custom role to administrator/)
    end

    it 'raises RecordNotFound for a role from another account' do
      other_role = Overlay::CustomRole.create!(
        name: 'other_role',
        account: other_account,
        permissions: %w[conversation_read]
      )
      expect do
        described_class.assign_role(
          user: agent_user, role_name: 'other_role', account: account
        )
      end.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  describe '.revoke_role' do
    it 'revokes a custom role, reverting to default agent permissions' do
      agent_au.update!(custom_role_id: billing_role.id)
      result = described_class.revoke_role(user: agent_user, account: account)
      expect(result.custom_role_id).to be_nil
    end
  end

  describe '.list_roles' do
    it 'returns roles scoped to the account, ordered by name' do
      Overlay::CustomRole.create!(
        name: 'alpha',
        account: account,
        permissions: %w[conversation_read]
      )
      Overlay::CustomRole.create!(
        name: 'zeta',
        account: other_account,
        permissions: %w[conversation_read]
      )
      roles = described_class.list_roles(account: account)
      expect(roles.pluck(:name)).not_to include('zeta')
      expect(roles.pluck(:name)).to include('alpha', 'billing_only')
    end
  end

  describe '.user_permissions' do
    it 'returns ALL permissions for administrator' do
      perms = described_class.user_permissions(user: admin_user, account: account)
      expect(perms).to match_array(Overlay::CustomRole::VALID_PERMISSIONS)
    end

    it 'returns default agent permissions when no custom role' do
      perms = described_class.user_permissions(user: agent_user, account: account)
      expect(perms).to match_array(Overlay::CustomRole::DEFAULT_AGENT_PERMISSIONS)
    end

    it 'returns custom role permissions when assigned' do
      agent_au.update!(custom_role_id: billing_role.id)
      perms = described_class.user_permissions(user: agent_user, account: account)
      expect(perms).to match_array(%w[conversation_read contact_read report_read billing_manage])
    end
  end

  describe '.seed_default_roles' do
    it 'creates the 5 default seed roles' do
      # billing_only already exists from let! block, so we expect it not to duplicate
      roles = described_class.seed_default_roles(account: account)
      expect(roles.length).to eq(5)
      expect(account.overlay_custom_roles.pluck(:name)).to include(
        'agent', 'admin', 'billing_only', 'escalation_lead', 'auditor'
      )
    end

    it 'is idempotent -- running twice does not duplicate roles' do
      described_class.seed_default_roles(account: account)
      described_class.seed_default_roles(account: account)
      expect(account.overlay_custom_roles.where(name: 'agent').count).to eq(1)
    end
  end
end
