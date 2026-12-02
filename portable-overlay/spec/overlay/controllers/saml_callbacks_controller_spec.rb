# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::SamlCallbacksController, type: :request do
  let(:account) { create(:account) }
  let!(:saml_setting) do
    Overlay::SamlSetting.create!(
      account: account,
      sp_entity_id: 'https://chatwoot.ops.example.org',
      idp_sso_target_url: 'https://accounts.google.com/o/saml2/idp?idpid=EXAMPLE',
      idp_cert: "-----BEGIN CERTIFICATE-----\nMIIDdTCCAl2gAwIBAgILBAAAAAABFUtaw5Q...\n-----END CERTIFICATE-----",
      auto_provision: true,
      default_role: 'agent',
      enabled: true
    )
  end

  before do
    OmniAuth.config.test_mode = true
  end

  after do
    OmniAuth.config.test_mode = false
    OmniAuth.config.mock_auth[:saml] = nil
  end

  describe 'POST /auth/saml/callback' do
    context 'with valid SAML response' do
      before do
        OmniAuth.config.mock_auth[:saml] = OmniAuth::AuthHash.new(
          provider: 'saml',
          uid: 'agent@ops.example.org',
          info: { email: 'agent@ops.example.org', name: 'SAML Agent' },
          extra: { raw_info: OmniAuth::AuthHash.new(attributes: {}) }
        )
      end

      it 'signs in user and redirects to dashboard' do
        relay_state = { account_id: account.id }.to_json

        post '/auth/saml/callback',
             params: { RelayState: relay_state },
             env: { 'omniauth.auth' => OmniAuth.config.mock_auth[:saml] }

        expect(response).to redirect_to("/app/accounts/#{account.id}/dashboard")
      end

      it 'creates a new user when auto_provision is enabled' do
        relay_state = { account_id: account.id }.to_json

        expect {
          post '/auth/saml/callback',
               params: { RelayState: relay_state },
               env: { 'omniauth.auth' => OmniAuth.config.mock_auth[:saml] }
        }.to change(User, :count).by(1)
      end
    end

    context 'with auto_provision disabled and unknown user' do
      before do
        saml_setting.update!(auto_provision: false)
        OmniAuth.config.mock_auth[:saml] = OmniAuth::AuthHash.new(
          provider: 'saml',
          uid: 'unknown@ops.example.org',
          info: { email: 'unknown@ops.example.org', name: 'Unknown User' },
          extra: { raw_info: OmniAuth::AuthHash.new(attributes: {}) }
        )
      end

      it 'redirects to login with provision error message' do
        relay_state = { account_id: account.id }.to_json

        post '/auth/saml/callback',
             params: { RelayState: relay_state },
             env: { 'omniauth.auth' => OmniAuth.config.mock_auth[:saml] }

        expect(response).to redirect_to('/app/login')
        expect(flash[:alert]).to include('not found and auto-provisioning is disabled')
      end
    end

    context 'with invalid SAML response' do
      it 'redirects to login with error on failure' do
        # Simulate failure by not providing omniauth.auth
        post '/auth/saml/callback',
             params: { RelayState: { account_id: account.id }.to_json }

        expect(response).to redirect_to('/app/login')
      end
    end

    context 'with disabled SSO account' do
      before do
        saml_setting.update!(enabled: false)
        OmniAuth.config.mock_auth[:saml] = OmniAuth::AuthHash.new(
          provider: 'saml',
          uid: 'disabled@ops.example.org',
          info: { email: 'disabled@ops.example.org', name: 'Disabled User' },
          extra: { raw_info: OmniAuth::AuthHash.new(attributes: {}) }
        )
      end

      it 'still processes the callback since SSO was enabled when initiated' do
        # The callback itself doesn't re-check enabled status;
        # the SamlSessionsController gates initiation.
        # The callback still works if the IdP sends a valid response.
        relay_state = { account_id: account.id }.to_json

        post '/auth/saml/callback',
             params: { RelayState: relay_state },
             env: { 'omniauth.auth' => OmniAuth.config.mock_auth[:saml] }

        # Should still create user and redirect (the gate is at initiation, not callback)
        expect(response).to redirect_to("/app/accounts/#{account.id}/dashboard")
      end
    end
  end

  describe 'GET /auth/saml/callback' do
    it 'handles GET callback (some IdPs use GET)' do
      OmniAuth.config.mock_auth[:saml] = OmniAuth::AuthHash.new(
        provider: 'saml',
        uid: 'getagent@ops.example.org',
        info: { email: 'getagent@ops.example.org', name: 'GET Agent' },
        extra: { raw_info: OmniAuth::AuthHash.new(attributes: {}) }
      )
      relay_state = { account_id: account.id }.to_json

      get '/auth/saml/callback',
          params: { RelayState: relay_state },
          env: { 'omniauth.auth' => OmniAuth.config.mock_auth[:saml] }

      expect(response).to redirect_to("/app/accounts/#{account.id}/dashboard")
    end
  end
end
