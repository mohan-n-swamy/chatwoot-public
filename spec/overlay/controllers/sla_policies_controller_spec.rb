# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Overlay::SlaPoliciesController', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }

  let(:valid_params) do
    {
      sla_policy: {
        name: 'Premium SLA',
        first_response_time_threshold: 1800,
        resolution_time_threshold: 86_400,
        priority: 5
      }
    }
  end

  describe 'GET /api/v1/accounts/:account_id/overlay/sla_policies' do
    # Test 1: Admin can CRUD SLA policies (index part)
    it 'returns all SLA policies for admin' do
      Overlay::SlaPolicy.create!(
        name: 'Test SLA', first_response_time_threshold: 3600, account: account
      )

      get "/api/v1/accounts/#{account.id}/overlay/sla_policies",
          headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['data'].length).to eq(1)
    end

    # Test 2: Agent without sla_manage gets 401 (Chatwoot returns 401 for Pundit denials)
    it 'returns 401 unauthorized for agent without sla_manage permission' do
      get "/api/v1/accounts/#{account.id}/overlay/sla_policies",
          headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST /api/v1/accounts/:account_id/overlay/sla_policies' do
    # Test 1 continued: Admin can create
    it 'creates a SLA policy' do
      post "/api/v1/accounts/#{account.id}/overlay/sla_policies",
           headers: admin.create_new_auth_token,
           params: valid_params, as: :json

      expect(response).to have_http_status(:created)
      expect(response.parsed_body['data']['name']).to eq('Premium SLA')
    end

    # Test 4: Create validates at least one threshold
    it 'rejects policy without thresholds' do
      post "/api/v1/accounts/#{account.id}/overlay/sla_policies",
           headers: admin.create_new_auth_token,
           params: { sla_policy: { name: 'Empty' } }, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end

    # Test 3: Policies scoped to current account
    it 'scopes policies to current account' do
      other_account = create(:account)
      Overlay::SlaPolicy.create!(
        name: 'Other', first_response_time_threshold: 3600, account: other_account
      )

      get "/api/v1/accounts/#{account.id}/overlay/sla_policies",
          headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['data'].length).to eq(0)
    end
  end

  describe 'PATCH /api/v1/accounts/:account_id/overlay/sla_policies/:id' do
    it 'updates a SLA policy' do
      policy = Overlay::SlaPolicy.create!(
        name: 'Old Name', first_response_time_threshold: 3600, account: account
      )

      patch "/api/v1/accounts/#{account.id}/overlay/sla_policies/#{policy.id}",
            headers: admin.create_new_auth_token,
            params: { sla_policy: { name: 'New Name' } }, as: :json

      expect(response).to have_http_status(:ok)
      expect(policy.reload.name).to eq('New Name')
    end
  end

  describe 'DELETE /api/v1/accounts/:account_id/overlay/sla_policies/:id' do
    it 'deletes a SLA policy' do
      policy = Overlay::SlaPolicy.create!(
        name: 'Delete Me', first_response_time_threshold: 3600, account: account
      )

      delete "/api/v1/accounts/#{account.id}/overlay/sla_policies/#{policy.id}",
             headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:no_content)
      expect(Overlay::SlaPolicy.find_by(id: policy.id)).to be_nil
    end
  end
end
