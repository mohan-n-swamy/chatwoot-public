# frozen_string_literal: true

require 'rails_helper'

# SECURITY: Security maintainer must review -- tests for Overlay permission retrofit on CsatSurveyResponsePolicy
RSpec.describe CsatSurveyResponsePolicy, type: :policy do
  let(:account) { create(:account) }

  let(:admin_au) { create(:account_user, account: account, user: create(:user), role: :administrator) }
  let(:agent_au) { create(:account_user, account: account, user: create(:user), role: :agent) }

  let(:report_reader_role) do
    Overlay::CustomRole.create!(name: 'report_reader', account: account, permissions: %w[report_read conversation_read])
  end
  let(:report_reader_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: report_reader_role.id)
    au
  end

  let(:other_role) do
    Overlay::CustomRole.create!(name: 'other', account: account, permissions: %w[conversation_read contact_read])
  end
  let(:other_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: other_role.id)
    au
  end

  let(:record) { CsatSurveyResponse.new(account: account) }

  describe 'index action' do
    it 'allows administrator' do
      expect(described_class.new({ user: admin_au.user, account: admin_au.account, account_user: admin_au }, record).index?).to be true
    end

    it 'allows agent with report_read' do
      expect(described_class.new({ user: report_reader_au.user, account: report_reader_au.account, account_user: report_reader_au }, record).index?).to be true
    end

    it 'denies default agent' do
      expect(described_class.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, record).index?).to be false
    end

    it 'denies agent with different permission' do
      expect(described_class.new({ user: other_au.user, account: other_au.account, account_user: other_au }, record).index?).to be false
    end
  end
end
