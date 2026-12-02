# frozen_string_literal: true

require 'rails_helper'

RSpec.describe UserPolicy, type: :policy do
  subject(:user_policy) { described_class }

  let(:account) { create(:account) }

  let(:administrator) { create(:user, :administrator, account: account) }
  let(:agent) { create(:user, account: account) }
  let(:user) { create(:user, account: account) }
  let(:administrator_context) { { user: administrator, account: account, account_user: account.account_users.first } }
  let(:agent_context) { { user: agent, account: account, account_user: account.account_users.first } }

  permissions :create?, :update?, :destroy? do
    context 'when administrator' do
      it { expect(user_policy).to permit(administrator_context, user) }
    end

    context 'when agent' do
      it { expect(user_policy).not_to permit(agent_context, user) }
    end
  end

  permissions :index? do
    # Overlay RBAC retrofit: index? now requires account_manage, not "any account member".
    # This is the fork's security contract — see spec/overlay/policies/user_policy_spec.rb.
    let(:account_manager_role) do
      Overlay::CustomRole.create!(name: 'account_manager', account: account, permissions: %w[account_manage])
    end
    let(:account_manager) do
      u = create(:user, account: account)
      account.account_users.find_by(user: u).update!(custom_role_id: account_manager_role.id)
      u
    end
    let(:account_manager_context) { { user: account_manager, account: account, account_user: account.account_users.find_by(user: account_manager) } }

    context 'when administrator' do
      it { expect(user_policy).to permit(administrator_context, user) }
    end

    context 'when agent with account_manage' do
      it { expect(user_policy).to permit(account_manager_context, user) }
    end

    context 'when default agent (no account_manage)' do
      it { expect(user_policy).not_to permit(agent_context, user) }
    end
  end
end
