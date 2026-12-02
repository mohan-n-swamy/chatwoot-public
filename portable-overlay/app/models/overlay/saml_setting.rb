# frozen_string_literal: true

module Overlay
  class SamlSetting < ApplicationRecord
    self.table_name = 'overlay_saml_settings'

    belongs_to :account

    validates :sp_entity_id, presence: true
    validates :idp_sso_target_url, presence: true,
              format: { with: URI::DEFAULT_PARSER.make_regexp(%w[http https]) }
    validates :idp_slo_target_url,
              format: { with: URI::DEFAULT_PARSER.make_regexp(%w[http https]) },
              if: -> { idp_slo_target_url.present? }
    validates :account_id, uniqueness: true
    validate :cert_or_fingerprint_present

    # Encryption at rest for the IdP cert. Gated on encryption being configured so the
    # model still boots/saves on installs without ACTIVE_RECORD_ENCRYPTION_* keys
    # (matches the upstream channel models, e.g. Channel::Instagram).
    encrypts :idp_cert if Chatwoot.encryption_configured?

    def saml_options
      {
        assertion_consumer_service_url: "#{sp_entity_id.chomp('/')}/auth/saml/callback",
        sp_entity_id: sp_entity_id,
        idp_sso_target_url: idp_sso_target_url,
        idp_slo_target_url: idp_slo_target_url,
        idp_cert: idp_cert,
        idp_cert_fingerprint: idp_cert_fingerprint,
        name_identifier_format: name_identifier_format,
        attribute_statements: attribute_statements
      }.compact
    end

    private

    def cert_or_fingerprint_present
      if idp_cert.blank? && idp_cert_fingerprint.blank?
        errors.add(:base, 'Either IdP certificate or certificate fingerprint must be provided')
      end
    end
  end
end
