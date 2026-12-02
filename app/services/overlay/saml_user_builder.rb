# frozen_string_literal: true

module Overlay
  class SamlUserBuilder
    def initialize(auth_hash, account)
      @auth = auth_hash
      @account = account
      @saml_setting = account.overlay_saml_setting
    end

    # Returns [user, account_user] tuple
    def perform
      email = extract_email.downcase  # IMPORTANT: normalize to lowercase
      name = extract_name

      user = User.find_by(email: email)

      if user
        user.update(name: name) if name.present? && user.name != name
        account_user = ensure_account_user(user)
      elsif @saml_setting.auto_provision?
        user = create_user(email, name)
        account_user = create_account_user(user)
      else
        raise SamlProvisionError, "User #{email} not found and auto-provisioning is disabled"
      end

      assign_role_from_saml(account_user)
      [user, account_user]
    end

    private

    def extract_email
      @auth.info&.email || @auth.uid
    end

    def extract_name
      # Access hash key directly to avoid OmniAuth::InfoHash#name fallback to email
      @auth.info&.[]('name') || @auth.info&.[](:name) ||
        [@auth.info&.first_name, @auth.info&.last_name].compact.join(' ').presence
    end

    def create_user(email, name)
      User.create!(
        email: email,
        name: name.presence || email.split('@').first,
        password: "#{SecureRandom.hex(8)}A1!",
        confirmed_at: Time.current  # skip email confirmation for SAML users
      )
    end

    def ensure_account_user(user)
      AccountUser.find_or_create_by!(user: user, account: @account) do |au|
        au.role = default_role_enum
      end
    end

    def create_account_user(user)
      AccountUser.create!(
        user: user,
        account: @account,
        role: default_role_enum
      )
    end

    def default_role_enum
      @saml_setting.sso_default_role == 'admin' ? :administrator : :agent
    end

    def assign_role_from_saml(account_user)
      saml_role = @auth.extra&.raw_info&.attributes&.dig('role')&.first
      return unless saml_role.present?

      # If custom roles exist (from F2 overlay), map SAML role to them
      if defined?(Overlay::CustomRole)
        custom_role = Overlay::CustomRole.find_by(account: @account, name: saml_role)
        account_user.update(custom_role: custom_role) if custom_role
      end
    end
  end

  class SamlProvisionError < StandardError; end
end
