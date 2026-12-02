# frozen_string_literal: true

module Overlay
  class SamlSessionsController < ApplicationController
    def new
      account = Account.find(params[:account_id])
      saml_setting = account.overlay_saml_setting

      unless saml_setting&.enabled?
        redirect_to '/app/login', alert: 'SSO is not enabled for this account'
        return
      end

      session[:saml_account_id] = account.id
      relay_state = { account_id: account.id }.to_json
      redirect_to "/auth/saml?RelayState=#{CGI.escape(relay_state)}"
    end
  end
end
