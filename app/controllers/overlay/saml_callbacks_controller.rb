# frozen_string_literal: true

module Overlay
  class SamlCallbacksController < ActionController::Base
    include Devise::Controllers::Helpers

    skip_before_action :verify_authenticity_token

    def saml
      account = find_account
      auth_hash = request.env['omniauth.auth']

      return redirect_to '/app/login', alert: 'SAML authentication failed' if account.nil? || auth_hash.nil?

      begin
        user, _account_user = Overlay::SamlUserBuilder.new(auth_hash, account).perform
        # Prevent session fixation: drop any pre-auth session before establishing the
        # authenticated one (this controller skips Devise's ApplicationController hooks).
        reset_session
        sign_in(user)
        redirect_to "/app/accounts/#{account.id}/dashboard"
      rescue Overlay::SamlProvisionError => e
        redirect_to '/app/login', alert: e.message
      rescue StandardError => e
        Rails.logger.error("SAML login failed: #{e.message}")
        redirect_to '/app/login', alert: 'SAML authentication failed'
      end
    end

    def failure
      redirect_to '/app/login', alert: 'SAML authentication failed'
    end

    private

    # Resolve the target account for this SSO callback.
    #
    # SECURITY: the session value (set in SamlSessionsController#new when SSO is
    # initiated) is the TRUSTED source — it proves this browser actually started an
    # SSO flow for that account, so we honor it even if SSO was toggled off mid-flight.
    # RelayState travels through the IdP as an opaque, attacker-influenceable string,
    # so it is only a fallback for when the session cookie did not survive the IdP
    # round-trip, and that fallback is gated on the account currently having SSO
    # enabled. Together this blocks RelayState account-id injection (logging a victim
    # into an arbitrary account) while preserving legitimate SSO completion.
    def find_account
      session_account = Account.find_by(id: session[:saml_account_id])
      return session_account if session_account

      relay_account = account_from_relay_state
      return relay_account if relay_account&.overlay_saml_setting&.enabled?

      nil
    end

    def account_from_relay_state
      relay_state = params['RelayState']
      return nil if relay_state.blank?

      account_id = JSON.parse(relay_state)['account_id']
      Account.find_by(id: account_id)
    rescue JSON::ParserError
      nil
    end
  end
end
