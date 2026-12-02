# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Api::V1::Accounts::Overlay::CapacityController, type: :controller do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:agent_in_inbox) { create(:user, account: account) }
  let!(:inbox_member) { create(:inbox_member, inbox: inbox, user: agent_in_inbox, max_open_conversations: 10) }

  before do
    allow(OnlineStatusTracker).to receive(:get_status).and_return('online')
  end

  describe 'GET #show' do
    context 'as admin' do
      before { sign_in(admin) }

      it 'returns capacity report with 200' do
        create_list(:conversation, 3, inbox: inbox, assignee: agent_in_inbox, account: account, status: :open)

        get :show, params: { account_id: account.id, inbox_id: inbox.id }

        expect(response).to have_http_status(:ok)
        data = response.parsed_body['data']
        expect(data.length).to eq(1)
        expect(data.first['user_id']).to eq(agent_in_inbox.id)
        expect(data.first['current_open']).to eq(3)
        expect(data.first['max_capacity']).to eq(10)
      end
    end

    context 'as agent without inbox_manage permission' do
      before { sign_in(agent) }

      it 'returns 403 forbidden' do
        get :show, params: { account_id: account.id, inbox_id: inbox.id }

        expect(response).to have_http_status(:forbidden)
      end
    end
  end

  describe 'PATCH #update' do
    context 'as admin' do
      before { sign_in(admin) }

      it 'updates agent capacities and returns 200' do
        patch :update, params: {
          account_id: account.id,
          inbox_id: inbox.id,
          members: [
            { user_id: agent_in_inbox.id, max_open_conversations: 20 }
          ]
        }

        expect(response).to have_http_status(:ok)
        expect(inbox_member.reload.max_open_conversations).to eq(20)
      end

      it 'rejects negative max_open_conversations with 422' do
        patch :update, params: {
          account_id: account.id,
          inbox_id: inbox.id,
          members: [
            { user_id: agent_in_inbox.id, max_open_conversations: -5 }
          ]
        }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to include('non-negative')
      end

      it 'returns 404 for invalid user_id (not in inbox)' do
        other_user = create(:user, account: account)

        expect do
          patch :update, params: {
            account_id: account.id,
            inbox_id: inbox.id,
            members: [
              { user_id: other_user.id, max_open_conversations: 10 }
            ]
          }
        end.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    context 'as agent without inbox_manage' do
      before { sign_in(agent) }

      it 'returns 403 forbidden' do
        patch :update, params: {
          account_id: account.id,
          inbox_id: inbox.id,
          members: [
            { user_id: agent_in_inbox.id, max_open_conversations: 20 }
          ]
        }

        expect(response).to have_http_status(:forbidden)
      end
    end
  end

  describe 'account scoping' do
    let(:other_account) { create(:account) }
    let(:other_inbox) { create(:inbox, account: other_account) }

    before { sign_in(admin) }

    it 'cannot access inboxes from another account' do
      expect do
        get :show, params: { account_id: account.id, inbox_id: other_inbox.id }
      end.to raise_error(ActiveRecord::RecordNotFound)
    end
  end
end
