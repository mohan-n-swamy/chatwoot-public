# frozen_string_literal: true

module Overlay
  class SamlSettingsResolver
    def initialize(env)
      @env = env
      @request = Rack::Request.new(env)
    end

    def resolve
      account = find_account_from_request
      return unless account

      saml_setting = account.overlay_saml_setting
      return unless saml_setting&.enabled?

      strategy = @env['omniauth.strategy']
      strategy.options.merge!(saml_setting.saml_options)
    end

    private

    def find_account_from_request
      account_id = @request.params['account_id'] ||
                   parse_relay_state_account_id
      Account.find_by(id: account_id)
    end

    def parse_relay_state_account_id
      relay_state = @request.params['RelayState']
      return nil unless relay_state.present?

      JSON.parse(relay_state)['account_id']
    rescue JSON::ParserError
      nil
    end
  end
end
