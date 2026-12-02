# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::AuditLogPolicy, type: :policy do
  let(:account) { create(:account) }

  let(:administrator) do
    user = create(:user, account: account)
    create(:account_user, user: user, account: account, role: :administrator)
    user
  end

  let(:agent) do
    user = create(:user, account: account)
    create(:account_user, user: user, account: account, role: :agent)
    user
  end

  let(:admin_account_user) { account.account_users.find_by(user: administrator) }
  let(:agent_account_user) { account.account_users.find_by(user: agent) }

  describe '#index?' do
    it 'permits administrators' do
      policy = described_class.new(admin_account_user, Audited::Audit)
      expect(policy.index?).to be true
    end

    it 'denies agents' do
      policy = described_class.new(agent_account_user, Audited::Audit)
      expect(policy.index?).to be false
    end
  end

  describe '#show?' do
    it 'permits administrators' do
      policy = described_class.new(admin_account_user, Audited::Audit)
      expect(policy.show?).to be true
    end

    it 'denies agents' do
      policy = described_class.new(agent_account_user, Audited::Audit)
      expect(policy.show?).to be false
    end
  end

  describe 'Scope' do
    before do
      # Create some audit records by triggering model changes
      Audited.store[:audited_user] = administrator
      account.update!(name: 'Trigger audit')
    end

    after do
      Audited.store.clear
    end

    it 'resolves to all audits for administrators' do
      scope = described_class::Scope.new(admin_account_user, Audited::Audit)
      expect(scope.resolve).to eq(Audited::Audit.all)
    end

    it 'resolves to no audits for agents' do
      scope = described_class::Scope.new(agent_account_user, Audited::Audit)
      expect(scope.resolve).to be_empty
    end
  end
end
