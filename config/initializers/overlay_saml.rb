# frozen_string_literal: true

# Overlay SAML SSO initializer
#
# Configures OmniAuth SAML strategy with dynamic per-account settings.
# Uses a separate Devise.setup block — does NOT modify upstream's devise.rb.
#
# SAML association moved inline to Account model (to_prepare unreliable in test env).

Devise.setup do |config|
  config.omniauth :saml,
    setup: ->(env) {
      Overlay::SamlSettingsResolver.new(env).resolve
    }
end
