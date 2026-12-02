# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::SamlSetting, type: :model do
  let(:account) { create(:account) }

  let(:valid_attributes) do
    {
      account: account,
      sp_entity_id: 'https://chatwoot.ops.example.org',
      idp_sso_target_url: 'https://accounts.google.com/o/saml2/idp?idpid=EXAMPLE',
      idp_cert: "-----BEGIN CERTIFICATE-----\nMIIDdTCCAl2gAwIBAgILBAAAAAABFUtaw5Q...\n-----END CERTIFICATE-----",
      enabled: true
    }
  end

  describe 'validations' do
    it 'is valid with a certificate' do
      setting = described_class.new(valid_attributes)
      expect(setting).to be_valid
    end

    it 'is valid with a fingerprint instead of certificate' do
      attrs = valid_attributes.except(:idp_cert).merge(
        idp_cert_fingerprint: 'AB:CD:EF:01:23:45:67:89:AB:CD:EF:01:23:45:67:89:AB:CD:EF:01'
      )
      setting = described_class.new(attrs)
      expect(setting).to be_valid
    end

    it 'rejects when both cert and fingerprint are blank' do
      attrs = valid_attributes.except(:idp_cert)
      setting = described_class.new(attrs)
      expect(setting).not_to be_valid
      expect(setting.errors[:base]).to include('Either IdP certificate or certificate fingerprint must be provided')
    end

    it 'rejects invalid URL format for idp_sso_target_url' do
      attrs = valid_attributes.merge(idp_sso_target_url: 'not-a-url')
      setting = described_class.new(attrs)
      expect(setting).not_to be_valid
      expect(setting.errors[:idp_sso_target_url]).to be_present
    end

    it 'requires sp_entity_id' do
      attrs = valid_attributes.merge(sp_entity_id: nil)
      setting = described_class.new(attrs)
      expect(setting).not_to be_valid
      expect(setting.errors[:sp_entity_id]).to include("can't be blank")
    end

    it 'requires idp_sso_target_url' do
      attrs = valid_attributes.merge(idp_sso_target_url: nil)
      setting = described_class.new(attrs)
      expect(setting).not_to be_valid
      expect(setting.errors[:idp_sso_target_url]).to be_present
    end

    it 'enforces one setting per account (uniqueness)' do
      described_class.create!(valid_attributes)
      duplicate = described_class.new(valid_attributes)
      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:account_id]).to include('has already been taken')
    end
  end

  describe '#saml_options' do
    it 'returns correct hash with all expected keys' do
      setting = described_class.new(valid_attributes)
      options = setting.saml_options

      expect(options[:assertion_consumer_service_url]).to eq('https://chatwoot.ops.example.org/auth/saml/callback')
      expect(options[:sp_entity_id]).to eq('https://chatwoot.ops.example.org')
      expect(options[:idp_sso_target_url]).to eq('https://accounts.google.com/o/saml2/idp?idpid=EXAMPLE')
      expect(options[:idp_cert]).to be_present
      expect(options[:name_identifier_format]).to eq('urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress')
    end

    it 'omits nil values via compact' do
      setting = described_class.new(valid_attributes)
      options = setting.saml_options

      expect(options).not_to have_key(:idp_slo_target_url)
      expect(options).not_to have_key(:idp_cert_fingerprint)
    end
  end

  describe 'encryption' do
    it 'encrypts idp_cert at rest' do
      setting = described_class.create!(valid_attributes)

      # Read raw database value — should NOT be the plaintext cert
      raw_value = ActiveRecord::Base.connection.execute(
        "SELECT idp_cert FROM overlay_saml_settings WHERE id = #{setting.id}"
      ).first['idp_cert']

      # The raw value should be an encrypted blob, not the original cert text
      # Rails 7 encrypts stores a JSON payload with encrypted data
      expect(raw_value).not_to eq(valid_attributes[:idp_cert])
      # But decrypted via the model should return the original
      expect(setting.reload.idp_cert).to eq(valid_attributes[:idp_cert])
    end
  end

  describe 'associations' do
    it 'belongs to account' do
      assoc = described_class.reflect_on_association(:account)
      expect(assoc.macro).to eq(:belongs_to)
    end
  end

  describe 'defaults' do
    it 'sets default values' do
      setting = described_class.new
      expect(setting.name_identifier_format).to eq('urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress')
      expect(setting.sso_default_role).to eq('agent')
      expect(setting.auto_provision).to be true
      expect(setting.enabled).to be false
      expect(setting.attribute_statements).to eq({})
    end
  end
end
