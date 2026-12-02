# frozen_string_literal: true

# SECURITY: Security maintainer must review
#
# SAML settings are admin-only. Anyone with account_manage permission
# (from the custom roles overlay) can also manage SSO configuration.
module Overlay
  class SamlSettingPolicy < ApplicationPolicy
    def show?
      @account_user.administrator? || @account_user.has_permission?('account_manage')
    end

    def create?
      show?
    end

    def update?
      show?
    end

    def destroy?
      show?
    end

    def upload_metadata?
      show?
    end

    def sp_metadata?
      show?
    end
  end
end
