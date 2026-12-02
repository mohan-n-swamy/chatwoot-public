# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Overlay::CapacityController', type: :request do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:agent_in_inbox) { create(:user, account: account) }
  let!(:inbox_member) { create(:inbox_member, inbox: inbox, user: agent_in_inbox, max_open_conversations: 10) }

  let(:admin_headers) { admin.create_new_auth_token }
  let(:agent_headers) { agent.create_new_auth_token }
  let(:base_path) { "/api/v1/accounts/#{account.id}/overlay/inboxes/#{inbox.id}/capacity" }

  before do
    allow(OnlineStatusTracker).to receive(:get_status).and_return('online')
  end

  describe 'GET #show' do
    context 'as admin' do
      it 'returns capacity report with 200' do
        create_list(:conversation, 3, inbox: inbox, assignee: agent_in_inbox, account: account, status: :open)

        get base_path, headers: admin_headers

        expect(response).to have_http_status(:ok)
        data = response.parsed_body['data']
        expect(data.length).to eq(1)
        expect(data.first['user_id']).to eq(agent_in_inbox.id)
        expect(data.first['current_open']).to eq(3)
        expect(data.first['max_capacity']).to eq(10)
      end
    end

    context 'as agent without inbox_manage permission' do
      it 'returns 401 unauthorized' do
        get base_path, headers: agent_headers

        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe 'PATCH #update' do
    context 'as admin' do
      it 'updates agent capacities and returns 200' do
        patch base_path, params: {
          members: [
            { user_id: agent_in_inbox.id, max_open_conversations: 20 }
          ]
        }, headers: admin_headers, as: :json

        expect(response).to have_http_status(:ok)
        expect(inbox_member.reload.max_open_conversations).to eq(20)
      end

      it 'rejects negative max_open_conversations with 422' do
        patch base_path, params: {
          members: [
            { user_id: agent_in_inbox.id, max_open_conversations: -5 }
          ]
        }, headers: admin_headers, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to include('non-negative')
      end

      it 'returns 404 for invalid user_id (not in inbox)' do
        other_user = create(:user, account: account)

        patch base_path, params: {
          members: [
            { user_id: other_user.id, max_open_conversations: 10 }
          ]
        }, headers: admin_headers, as: :json

        expect(response).to have_http_status(:not_found)
      end
    end

    context 'as agent without inbox_manage' do
      it 'returns 401 unauthorized' do
        patch base_path, params: {
          members: [
            { user_id: agent_in_inbox.id, max_open_conversations: 20 }
          ]
        }, headers: agent_headers, as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe 'account scoping' do
    let(:other_account) { create(:account) }
    let(:other_inbox) { create(:inbox, account: other_account) }

    it 'cannot access inboxes from another account' do
      get "/api/v1/accounts/#{account.id}/overlay/inboxes/#{other_inbox.id}/capacity",
          headers: admin_headers

      expect(response).to have_http_status(:not_found)
    end
  end
end
