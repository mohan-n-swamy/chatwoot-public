# frozen_string_literal: true

# Overlay SAML SSO initializer
#
# Configures OmniAuth SAML strategy with dynamic per-account settings.
# Uses a separate Devise.setup block — does NOT modify upstream's devise.rb.
#
# Also patches Account model to include the saml_setting association.

Devise.setup do |config|
  config.omniauth :saml,
    setup: ->(env) {
      Overlay::SamlSettingsResolver.new(env).resolve
    }
end

Rails.application.config.to_prepare do
  # Add overlay_saml_setting has_one to Account
  unless Account.reflect_on_association(:overlay_saml_setting)
    Account.has_one :overlay_saml_setting,
                    class_name: 'Overlay::SamlSetting',
                    dependent: :destroy
  end
end
