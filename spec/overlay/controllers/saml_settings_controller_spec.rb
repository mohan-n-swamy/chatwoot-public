# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Api::V1::Accounts::Overlay::SamlSettingsController, type: :request do
  let(:account) { create(:account) }
  let(:admin_user) { create(:user, account: account, role: :administrator) }
  let(:agent_user) { create(:user, account: account, role: :agent) }

  let(:valid_params) do
    {
      saml_setting: {
        sp_entity_id: 'https://chatwoot.ops.example.org',
        idp_sso_target_url: 'https://accounts.google.com/o/saml2/idp?idpid=EXAMPLE',
        idp_cert: "-----BEGIN CERTIFICATE-----\nMIIDdTCCAl2gAwIBAgILBAAAAAABFUtaw5Q...\n-----END CERTIFICATE-----",
        sso_default_role: 'agent',
        auto_provision: true,
        enabled: true
      }
    }
  end

  let(:api_base) { "/api/v1/accounts/#{account.id}/overlay/saml_settings" }

  describe 'POST #create' do
    it 'admin can create SAML settings' do
      post api_base,
           params: valid_params,
           headers: admin_user.create_new_auth_token,
           as: :json

      expect(response).to have_http_status(:created)
      body = JSON.parse(response.body)
      expect(body['data']['sp_entity_id']).to eq('https://chatwoot.ops.example.org')
    end

    it 'agent gets 403' do
      post api_base,
           params: valid_params,
           headers: agent_user.create_new_auth_token,
           as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET #show' do
    it 'returns SAML settings without exposing idp_cert' do
      Overlay::SamlSetting.create!(
        account: account,
        sp_entity_id: 'https://chatwoot.ops.example.org',
        idp_sso_target_url: 'https://accounts.google.com/o/saml2/idp?idpid=EXAMPLE',
        idp_cert: "-----BEGIN CERTIFICATE-----\nSECRET...\n-----END CERTIFICATE-----"
      )

      get api_base,
          headers: admin_user.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body['data']['idp_cert']).to be_nil
      expect(body['data']['idp_cert_present']).to be true
    end

    it 'returns null data when no settings exist' do
      get api_base,
          headers: admin_user.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body['data']).to be_nil
    end
  end

  describe 'PUT #update' do
    let!(:saml_setting) do
      Overlay::SamlSetting.create!(
        account: account,
        sp_entity_id: 'https://chatwoot.ops.example.org',
        idp_sso_target_url: 'https://accounts.google.com/o/saml2/idp?idpid=EXAMPLE',
        idp_cert: "-----BEGIN CERTIFICATE-----\nOLD...\n-----END CERTIFICATE-----"
      )
    end

    it 'admin can update SAML settings' do
      put api_base,
          params: { saml_setting: { enabled: true } },
          headers: admin_user.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:ok)
      expect(saml_setting.reload.enabled).to be true
    end
  end

  describe 'DELETE #destroy' do
    let!(:saml_setting) do
      Overlay::SamlSetting.create!(
        account: account,
        sp_entity_id: 'https://chatwoot.ops.example.org',
        idp_sso_target_url: 'https://accounts.google.com/o/saml2/idp?idpid=EXAMPLE',
        idp_cert: "-----BEGIN CERTIFICATE-----\nDEL...\n-----END CERTIFICATE-----"
      )
    end

    it 'admin can delete SAML settings' do
      delete api_base,
             headers: admin_user.create_new_auth_token,
             as: :json

      expect(response).to have_http_status(:ok)
      expect(Overlay::SamlSetting.find_by(account: account)).to be_nil
    end
  end

  describe 'GET #sp_metadata' do
    let!(:saml_setting) do
      Overlay::SamlSetting.create!(
        account: account,
        sp_entity_id: 'https://chatwoot.ops.example.org',
        idp_sso_target_url: 'https://accounts.google.com/o/saml2/idp?idpid=EXAMPLE',
        idp_cert: "-----BEGIN CERTIFICATE-----\nMETA...\n-----END CERTIFICATE-----"
      )
    end

    it 'returns valid SP metadata XML' do
      get "#{api_base}/sp_metadata",
          headers: admin_user.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.content_type).to include('xml')
      expect(response.body).to include('EntityDescriptor')
      expect(response.body).to include('https://chatwoot.ops.example.org')
    end
  end

  describe 'POST #upload_metadata' do
    it 'parses XML metadata and returns pre-filled values' do
      metadata_xml = <<~XML
        <?xml version="1.0" encoding="UTF-8"?>
        <md:EntityDescriptor xmlns:md="urn:oasis:names:tc:SAML:2.0:metadata"
          entityID="https://accounts.google.com/o/saml2?idpid=C01example">
          <md:IDPSSODescriptor
            WantAuthnRequestsSigned="false"
            protocolSupportEnumeration="urn:oasis:names:tc:SAML:2.0:protocol">
            <md:KeyDescriptor use="signing">
              <ds:KeyInfo xmlns:ds="http://www.w3.org/2000/09/xmldsig#">
                <ds:X509Data>
                  <ds:X509Certificate>MIIDdTCCAl2gAwIBAgILBAAAAAABFUtaw5Q</ds:X509Certificate>
                </ds:X509Data>
              </ds:KeyInfo>
            </md:KeyDescriptor>
            <md:NameIDFormat>urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress</md:NameIDFormat>
            <md:SingleSignOnService
              Binding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST"
              Location="https://accounts.google.com/o/saml2/idp?idpid=C01example"/>
          </md:IDPSSODescriptor>
        </md:EntityDescriptor>
      XML

      file = Rack::Test::UploadedFile.new(
        StringIO.new(metadata_xml), 'application/xml', false, original_filename: 'metadata.xml'
      )

      post "#{api_base}/upload_metadata",
           params: { file: file },
           headers: admin_user.create_new_auth_token

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body['data']['idp_sso_target_url']).to be_present
    end
  end
end
