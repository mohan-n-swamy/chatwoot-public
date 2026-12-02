# frozen_string_literal: true

require 'rails_helper'

# SECURITY: Security maintainer must review -- tests for Overlay permission retrofit on ReportPolicy
RSpec.describe ReportPolicy, type: :policy do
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

  let(:report_manager_role) do
    Overlay::CustomRole.create!(name: 'report_manager', account: account, permissions: %w[report_read report_manage conversation_read])
  end
  let(:report_manager_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: report_manager_role.id)
    au
  end

  let(:record) { account }

  describe 'view actions' do
    it 'allows administrator' do
      expect(described_class.new(admin_au, record).index?).to be true
    end

    it 'allows agent with report_read' do
      expect(described_class.new(report_reader_au, record).index?).to be true
    end

    it 'denies default agent' do
      expect(described_class.new(agent_au, record).index?).to be false
    end
  end

  describe 'manage actions' do
    it 'allows administrator' do
      expect(described_class.new(admin_au, record).manage?).to be true
    end

    it 'allows agent with report_manage' do
      expect(described_class.new(report_manager_au, record).manage?).to be true
    end

    it 'denies agent with only report_read' do
      expect(described_class.new(report_reader_au, record).manage?).to be false
    end
  end
end
