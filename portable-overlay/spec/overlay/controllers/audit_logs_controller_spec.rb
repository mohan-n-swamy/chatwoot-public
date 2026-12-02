# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Overlay::AuditLogsController', type: :request do
  let(:account) { create(:account) }
  let(:other_account) { create(:account) }

  let(:admin_user) { create(:user, account: account, role: :administrator) }
  let(:agent_user) { create(:user, account: account, role: :agent) }

  let(:admin_headers) { admin_user.create_new_auth_token }
  let(:agent_headers) { agent_user.create_new_auth_token }

  let(:base_path) { "/api/v1/accounts/#{account.id}/overlay/audit_logs" }

  before do
    # Generate audit records by making model changes
    Audited.store[:audited_user] = admin_user

    # Create some auditable changes in the current account
    account.update!(name: 'Audited Name Change')

    inbox = create(:inbox, account: account, name: 'Test Inbox')
    inbox.update!(enable_auto_assignment: false)

    team = create(:team, account: account, name: 'Test Team')
    team.update!(name: 'Renamed Team')
    team.destroy!

    # Create audit records in another account (should NOT appear in results)
    other_account.update!(name: 'Other Account Change')

    Audited.store.clear
  end

  # Test 1: Admin can list audit logs
  describe 'GET #index' do
    it 'returns 200 for administrators' do
      get base_path, headers: admin_headers
      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body['data']).to be_an(Array)
      expect(body['meta']).to include('page', 'total_pages', 'total_count')
    end

    # Test 2: Agent gets 403 on audit log index
    it 'returns 401/403 for agents' do
      get base_path, headers: agent_headers
      expect(response).to have_http_status(:unauthorized)
    end

    # Test 3: Audit logs are scoped to current account
    it 'does not include audits from other accounts' do
      get base_path, headers: admin_headers
      body = response.parsed_body
      auditable_ids = body['data'].select { |a| a['auditable_type'] == 'Account' }.map { |a| a['auditable_id'] }
      expect(auditable_ids).not_to include(other_account.id)
    end

    # Test 4: Filter by auditable_type works
    it 'filters by auditable_type' do
      get "#{base_path}?auditable_type=Team", headers: admin_headers
      body = response.parsed_body
      types = body['data'].map { |a| a['auditable_type'] }.uniq
      expect(types).to eq(['Team'])
    end

    # Test 5: Filter by user_id works
    it 'filters by user_id' do
      get "#{base_path}?user_id=#{admin_user.id}", headers: admin_headers
      body = response.parsed_body
      user_ids = body['data'].map { |a| a['user']['id'] }.uniq
      expect(user_ids).to eq([admin_user.id])
    end

    # Test 6: Filter by date range works
    it 'filters by date range' do
      get "#{base_path}?since=#{1.day.ago.iso8601}&until=#{1.day.from_now.iso8601}", headers: admin_headers
      body = response.parsed_body
      expect(body['data']).to be_an(Array)
      # All returned audits should be within the date range
      body['data'].each do |audit|
        ts = Time.zone.parse(audit['created_at'])
        expect(ts).to be >= 1.day.ago
        expect(ts).to be <= 1.day.from_now
      end
    end

    # Test 7: Filter by action_type works
    it 'filters by action_type' do
      get "#{base_path}?action_type=destroy", headers: admin_headers
      body = response.parsed_body
      actions = body['data'].map { |a| a['action'] }.uniq
      expect(actions).to eq(['destroy'])
    end

    # Test 8: Pagination returns correct page
    it 'returns pagination metadata' do
      get "#{base_path}?page=1", headers: admin_headers
      body = response.parsed_body
      expect(body['meta']['page']).to eq(1)
      expect(body['meta']['total_pages']).to be >= 1
      expect(body['meta']['total_count']).to be >= 1
    end
  end

  # Test 9: Show returns single audit with full changes
  describe 'GET #show' do
    it 'returns a single audit with full audited_changes' do
      # Get the first audit for this account
      audit = Audited::Audit.where(auditable_type: 'Account', auditable_id: account.id).first
      get "#{base_path}/#{audit.id}", headers: admin_headers
      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body['data']['id']).to eq(audit.id)
      expect(body['data']['audited_changes']).to be_present
    end

    # Test 10: Show for audit from different account returns 404
    it 'returns 404 for audit from a different account' do
      other_audit = Audited::Audit.where(auditable_type: 'Account', auditable_id: other_account.id).first
      get "#{base_path}/#{other_audit.id}", headers: admin_headers
      expect(response).to have_http_status(:not_found)
    end
  end
end
