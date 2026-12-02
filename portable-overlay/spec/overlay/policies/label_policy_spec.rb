# frozen_string_literal: true

require 'rails_helper'

# SECURITY: Security maintainer must review -- tests for Overlay permission retrofit on LabelPolicy
RSpec.describe LabelPolicy, type: :policy do
  let(:account) { create(:account) }

  let(:admin_au) { create(:account_user, account: account, user: create(:user), role: :administrator) }
  let(:agent_au) { create(:account_user, account: account, user: create(:user), role: :agent) }

  let(:label_role) do
    Overlay::CustomRole.create!(name: 'label_mgr', account: account, permissions: %w[label_manage conversation_read])
  end
  let(:label_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: label_role.id)
    au
  end

  let(:record) { Label.new(account: account) }

  describe 'all actions' do
    it 'allows administrator' do
      expect(described_class.new(admin_au, record).index?).to be true
      expect(described_class.new(admin_au, record).create?).to be true
    end

    it 'allows agent with label_manage' do
      expect(described_class.new(label_au, record).index?).to be true
      expect(described_class.new(label_au, record).create?).to be true
    end

    it 'denies default agent' do
      expect(described_class.new(agent_au, record).index?).to be false
      expect(described_class.new(agent_au, record).create?).to be false
    end
  end
end
