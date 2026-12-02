# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Overlay::CustomRolesController', type: :request do
  let(:account) { create(:account) }
  let(:other_account) { create(:account) }

  let(:admin_user) { create(:user) }
  let!(:admin_au) { create(:account_user, account: account, user: admin_user, role: :administrator) }

  let(:agent_user) { create(:user) }
  let!(:agent_au) { create(:account_user, account: account, user: agent_user, role: :agent) }

  let!(:existing_role) do
    Overlay::CustomRole.create!(
      name: 'billing_only',
      account: account,
      permissions: %w[conversation_read contact_read report_read billing_manage]
    )
  end

  let(:base_path) { "/api/v1/accounts/#{account.id}/overlay/custom_roles" }

  describe 'GET /index' do
    it 'returns all roles for the account when admin' do
      get base_path, headers: admin_user.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      data = response.parsed_body['data']
      expect(data.length).to eq(1)
      expect(data.first['name']).to eq('billing_only')
    end

    it 'returns 403 when agent without role_manage permission' do
      get base_path, headers: agent_user.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
    end

    it 'does not return roles from other accounts' do
      Overlay::CustomRole.create!(
        name: 'other_role',
        account: other_account,
        permissions: %w[conversation_read]
      )
      get base_path, headers: admin_user.create_new_auth_token, as: :json
      data = response.parsed_body['data']
      expect(data.map { |r| r['name'] }).not_to include('other_role')
    end
  end

  describe 'POST /create' do
    it 'creates a role with valid permissions' do
      params = {
        custom_role: {
          name: 'new_role',
          description: 'A new role',
          permissions: %w[conversation_read contact_read]
        }
      }
      post base_path, params: params, headers: admin_user.create_new_auth_token, as: :json
      expect(response).to have_http_status(:created)
      data = response.parsed_body['data']
      expect(data['name']).to eq('new_role')
      expect(data['permissions']).to match_array(%w[conversation_read contact_read])
    end

    it 'rejects invalid permissions with 422' do
      params = {
        custom_role: {
          name: 'bad_role',
          permissions: %w[conversation_read totally_invalid]
        }
      }
      post base_path, params: params, headers: admin_user.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'rejects creation by agent without role_manage' do
      params = {
        custom_role: {
          name: 'sneaky_role',
          permissions: %w[conversation_read]
        }
      }
      post base_path, params: params, headers: agent_user.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'PATCH /update' do
    it 'updates a role when admin' do
      params = {
        custom_role: {
          permissions: %w[conversation_read contact_read billing_manage audit_log_read]
        }
      }
      patch "#{base_path}/#{existing_role.id}",
            params: params,
            headers: admin_user.create_new_auth_token,
            as: :json
      expect(response).to have_http_status(:ok)
      expect(existing_role.reload.permissions).to include('audit_log_read')
    end
  end

  describe 'DELETE /destroy' do
    it 'deletes a role without users and returns 204' do
      delete "#{base_path}/#{existing_role.id}",
             headers: admin_user.create_new_auth_token,
             as: :json
      expect(response).to have_http_status(:no_content)
      expect(Overlay::CustomRole.find_by(id: existing_role.id)).to be_nil
    end

    it 'nullifies custom_role_id on users when role is deleted' do
      agent_au.update!(custom_role_id: existing_role.id)
      delete "#{base_path}/#{existing_role.id}",
             headers: admin_user.create_new_auth_token,
             as: :json
      expect(response).to have_http_status(:no_content)
      expect(agent_au.reload.custom_role_id).to be_nil
    end
  end
end
