# frozen_string_literal: true

require 'rails_helper'

RSpec.describe InboxPolicy, type: :policy do
  subject(:inbox_policy) { described_class }

  let(:account) { create(:account) }

  let(:administrator) { create(:user, :administrator, account: account) }
  let(:agent) { create(:user, account: account) }
  let(:inbox) { create(:inbox) }
  let(:administrator_context) { { user: administrator, account: account, account_user: account.account_users.first } }
  let(:agent_context) { { user: agent, account: account, account_user: account.account_users.first } }

  permissions :create?, :destroy?, :update?, :set_agent_bot? do
    context 'when administrator' do
      it { expect(inbox_policy).to permit(administrator_context, inbox) }
    end

    context 'when agent' do
      it { expect(inbox_policy).not_to permit(agent_context, inbox) }
    end
  end

  permissions :index? do
    # Overlay RBAC retrofit: index? now requires inbox_read, not "any account member".
    # This is the fork's security contract — see spec/overlay/policies/inbox_policy_spec.rb.
    let(:inbox_reader_role) do
      Overlay::CustomRole.create!(name: 'inbox_reader', account: account, permissions: %w[inbox_read])
    end
    let(:inbox_reader) do
      user = create(:user, account: account)
      account.account_users.find_by(user: user).update!(custom_role_id: inbox_reader_role.id)
      user
    end
    let(:inbox_reader_context) { { user: inbox_reader, account: account, account_user: account.account_users.find_by(user: inbox_reader) } }

    context 'when administrator' do
      it { expect(inbox_policy).to permit(administrator_context, inbox) }
    end

    context 'when agent with inbox_read' do
      it { expect(inbox_policy).to permit(inbox_reader_context, inbox) }
    end

    context 'when default agent (no inbox_read)' do
      it { expect(inbox_policy).not_to permit(agent_context, inbox) }
    end
  end
end
