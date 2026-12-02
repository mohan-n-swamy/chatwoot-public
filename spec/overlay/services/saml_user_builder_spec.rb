# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::SamlUserBuilder do
  let(:account) { create(:account) }
  let(:saml_setting) do
    Overlay::SamlSetting.create!(
      account: account,
      sp_entity_id: 'https://chatwoot.ops.example.org',
      idp_sso_target_url: 'https://accounts.google.com/o/saml2/idp?idpid=EXAMPLE',
      idp_cert: "-----BEGIN CERTIFICATE-----\nMIIDdTCCAl2gAwIBAgILBAAAAAABFUtaw5Q...\n-----END CERTIFICATE-----",
      auto_provision: true,
      sso_default_role: 'agent',
      enabled: true
    )
  end

  let(:auth_hash) do
    OmniAuth::AuthHash.new(
      provider: 'saml',
      uid: 'test@ops.example.org',
      info: { email: 'test@ops.example.org', name: 'Test User' },
      extra: { raw_info: OmniAuth::AuthHash.new(attributes: { 'role' => ['admin'] }) }
    )
  end

  before do
    OmniAuth.config.test_mode = true
    saml_setting # ensure it exists
  end

  after do
    OmniAuth.config.test_mode = false
  end

  describe '#perform' do
    context 'when user already exists' do
      let!(:existing_user) do
        create(:user, email: 'test@ops.example.org', name: 'Old Name')
      end

      it 'does not create a new user' do
        expect {
          described_class.new(auth_hash, account).perform
        }.not_to change(User, :count)
      end

      it 'updates user name from SAML response' do
        described_class.new(auth_hash, account).perform
        expect(existing_user.reload.name).to eq('Test User')
      end

      it 'creates AccountUser for existing user not in account' do
        expect {
          described_class.new(auth_hash, account).perform
        }.to change(AccountUser, :count).by(1)
      end

      it 'does not duplicate AccountUser if already in account' do
        create(:account_user, user: existing_user, account: account, role: :agent)
        expect {
          described_class.new(auth_hash, account).perform
        }.not_to change(AccountUser, :count)
      end
    end

    context 'when user does not exist and auto_provision is true' do
      it 'creates a new user' do
        expect {
          described_class.new(auth_hash, account).perform
        }.to change(User, :count).by(1)
      end

      it 'creates AccountUser with default role' do
        _user, account_user = described_class.new(auth_hash, account).perform
        expect(account_user.role).to eq('agent')
      end

      it 'sets confirmed_at so SAML users skip email confirmation' do
        user, _account_user = described_class.new(auth_hash, account).perform
        expect(user.confirmed_at).to be_present
      end
    end

    context 'when user does not exist and auto_provision is false' do
      before { saml_setting.update!(auto_provision: false) }

      it 'raises SamlProvisionError' do
        expect {
          described_class.new(auth_hash, account).perform
        }.to raise_error(Overlay::SamlProvisionError, /not found and auto-provisioning is disabled/)
      end
    end

    context 'when sso_default_role is admin' do
      before { saml_setting.update!(sso_default_role: 'admin') }

      it 'assigns administrator role to new AccountUser' do
        _user, account_user = described_class.new(auth_hash, account).perform
        expect(account_user.role).to eq('administrator')
      end
    end

    context 'email extraction' do
      it 'extracts email from auth.info.email' do
        user, _account_user = described_class.new(auth_hash, account).perform
        expect(user.email).to eq('test@ops.example.org')
      end

      it 'falls back to auth.uid when info.email is nil' do
        auth_no_email = OmniAuth::AuthHash.new(
          provider: 'saml',
          uid: 'fallback@ops.example.org',
          info: { name: 'Fallback User' },
          extra: { raw_info: OmniAuth::AuthHash.new(attributes: {}) }
        )
        user, _account_user = described_class.new(auth_no_email, account).perform
        expect(user.email).to eq('fallback@ops.example.org')
      end

      it 'normalizes email to lowercase' do
        mixed_case_auth = OmniAuth::AuthHash.new(
          provider: 'saml',
          uid: 'Test@ops.example.org',
          info: { email: 'Test@ops.example.org', name: 'Test User' },
          extra: { raw_info: OmniAuth::AuthHash.new(attributes: {}) }
        )
        user, _account_user = described_class.new(mixed_case_auth, account).perform
        expect(user.email).to eq('test@ops.example.org')
      end
    end

    context 'SAML role attribute mapping' do
      let!(:existing_user) do
        create(:user, email: 'test@ops.example.org', name: 'Test User')
      end

      it 'maps SAML role to custom role when Overlay::CustomRole is defined' do
        # CustomRole already exists from F2 overlay
        if defined?(Overlay::CustomRole)
          custom_role = Overlay::CustomRole.create!(
            account: account,
            name: 'admin',
            permissions: Overlay::CustomRole::VALID_PERMISSIONS
          )
          _user, account_user = described_class.new(auth_hash, account).perform
          expect(account_user.reload.custom_role).to eq(custom_role)
        else
          # If CustomRole is not loaded, verify no error is raised
          expect {
            described_class.new(auth_hash, account).perform
          }.not_to raise_error
        end
      end

      it 'ignores unknown SAML role name without error' do
        unknown_role_auth = OmniAuth::AuthHash.new(
          provider: 'saml',
          uid: 'test@ops.example.org',
          info: { email: 'test@ops.example.org', name: 'Test User' },
          extra: { raw_info: OmniAuth::AuthHash.new(attributes: { 'role' => ['nonexistent_role'] }) }
        )
        expect {
          described_class.new(unknown_role_auth, account).perform
        }.not_to raise_error
      end
    end

    context 'name extraction' do
      it 'uses name from info.name' do
        user, _account_user = described_class.new(auth_hash, account).perform
        expect(user.name).to eq('Test User')
      end

      it 'falls back to first_name + last_name' do
        name_parts_auth = OmniAuth::AuthHash.new(
          provider: 'saml',
          uid: 'parts@ops.example.org',
          info: { email: 'parts@ops.example.org', first_name: 'Jane', last_name: 'Doe' },
          extra: { raw_info: OmniAuth::AuthHash.new(attributes: {}) }
        )
        user, _account_user = described_class.new(name_parts_auth, account).perform
        expect(user.name).to eq('Jane Doe')
      end

      it 'falls back to email prefix when no name provided' do
        no_name_auth = OmniAuth::AuthHash.new(
          provider: 'saml',
          uid: 'noname@ops.example.org',
          info: { email: 'noname@ops.example.org' },
          extra: { raw_info: OmniAuth::AuthHash.new(attributes: {}) }
        )
        user, _account_user = described_class.new(no_name_auth, account).perform
        expect(user.name).to eq('noname')
      end
    end
  end
end
