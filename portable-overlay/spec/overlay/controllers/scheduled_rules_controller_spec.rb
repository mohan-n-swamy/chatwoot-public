# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Overlay::ScheduledRulesController', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }

  let(:valid_conditions) do
    [{ 'field' => 'status', 'operator' => 'equal_to', 'value' => 'open' }]
  end

  let(:valid_actions) do
    [{ 'action_type' => 'add_label', 'value' => 'test' }]
  end

  let(:rule_params) do
    {
      scheduled_rule: {
        name: 'Test Rule',
        description: 'A test scheduled rule',
        check_interval_minutes: 15,
        conditions: valid_conditions,
        actions: valid_actions
      }
    }
  end

  let!(:existing_rule) do
    Overlay::ScheduledRule.create!(
      name: 'Existing Rule',
      conditions: valid_conditions,
      actions: valid_actions,
      check_interval_minutes: 15,
      account: account
    )
  end

  # Helper for auth headers -- adapt to your project's auth setup
  def auth_headers(user)
    { 'Authorization' => "Bearer #{user.access_token.token}" }
  end

  describe 'admin access' do
    it 'GET index returns 200 with rules list' do
      get "/api/v1/accounts/#{account.id}/overlay/scheduled_rules",
          headers: auth_headers(admin)

      expect(response).to have_http_status(:ok)
      data = JSON.parse(response.body)['data']
      expect(data).to be_an(Array)
      expect(data.length).to eq(1)
    end

    it 'POST create returns 201' do
      post "/api/v1/accounts/#{account.id}/overlay/scheduled_rules",
           params: rule_params,
           headers: auth_headers(admin),
           as: :json

      expect(response).to have_http_status(:created)
      data = JSON.parse(response.body)['data']
      expect(data['name']).to eq('Test Rule')
    end

    it 'PATCH update returns 200' do
      patch "/api/v1/accounts/#{account.id}/overlay/scheduled_rules/#{existing_rule.id}",
            params: { scheduled_rule: { name: 'Updated Rule' } },
            headers: auth_headers(admin),
            as: :json

      expect(response).to have_http_status(:ok)
      expect(existing_rule.reload.name).to eq('Updated Rule')
    end

    it 'DELETE destroy returns 200' do
      delete "/api/v1/accounts/#{account.id}/overlay/scheduled_rules/#{existing_rule.id}",
             headers: auth_headers(admin)

      expect(response).to have_http_status(:ok)
      expect(Overlay::ScheduledRule.find_by(id: existing_rule.id)).to be_nil
    end

    it 'POST toggle flips enabled status' do
      expect(existing_rule.enabled).to be true

      post "/api/v1/accounts/#{account.id}/overlay/scheduled_rules/#{existing_rule.id}/toggle",
           headers: auth_headers(admin)

      expect(response).to have_http_status(:ok)
      expect(existing_rule.reload.enabled).to be false
    end

    it 'POST execute_now returns 200 with match count' do
      post "/api/v1/accounts/#{account.id}/overlay/scheduled_rules/#{existing_rule.id}/execute_now",
           headers: auth_headers(admin)

      expect(response).to have_http_status(:ok)
      data = JSON.parse(response.body)
      expect(data).to have_key('message')
    end
  end

  describe 'agent with automation_manage permission' do
    before do
      # Simulate automation_manage permission via custom role
      allow_any_instance_of(AccountUser).to receive(:has_permission?)
        .with('automation_manage').and_return(true)
    end

    it 'can list rules' do
      get "/api/v1/accounts/#{account.id}/overlay/scheduled_rules",
          headers: auth_headers(agent)

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'agent without automation_manage permission' do
    it 'gets 403 on index' do
      get "/api/v1/accounts/#{account.id}/overlay/scheduled_rules",
          headers: auth_headers(agent)

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'execute_now restriction' do
    before do
      allow_any_instance_of(AccountUser).to receive(:has_permission?)
        .with('automation_manage').and_return(true)
    end

    it 'returns 403 for non-admin even with automation_manage' do
      post "/api/v1/accounts/#{account.id}/overlay/scheduled_rules/#{existing_rule.id}/execute_now",
           headers: auth_headers(agent)

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'account scoping' do
    it 'cannot see rules from another account' do
      other_account = create(:account)
      other_rule = Overlay::ScheduledRule.create!(
        name: 'Other Rule',
        conditions: valid_conditions,
        actions: valid_actions,
        check_interval_minutes: 15,
        account: other_account
      )

      get "/api/v1/accounts/#{account.id}/overlay/scheduled_rules",
          headers: auth_headers(admin)

      data = JSON.parse(response.body)['data']
      rule_ids = data.map { |r| r['id'] }
      expect(rule_ids).not_to include(other_rule.id)
    end
  end

  describe 'validation errors' do
    it 'returns 422 for invalid conditions' do
      bad_params = rule_params.deep_dup
      bad_params[:scheduled_rule][:conditions] = [
        { 'field' => 'bogus', 'operator' => 'equal_to', 'value' => 'x' }
      ]

      post "/api/v1/accounts/#{account.id}/overlay/scheduled_rules",
           params: bad_params,
           headers: auth_headers(admin),
           as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'returns 422 for invalid actions' do
      bad_params = rule_params.deep_dup
      bad_params[:scheduled_rule][:actions] = [
        { 'action_type' => 'invalid_action' }
      ]

      post "/api/v1/accounts/#{account.id}/overlay/scheduled_rules",
           params: bad_params,
           headers: auth_headers(admin),
           as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end
end
