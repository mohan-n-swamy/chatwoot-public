# frozen_string_literal: true

# SECURITY: Security maintainer must review
module Overlay
  class CustomRolePolicy < ApplicationPolicy
    def index?
      @account_user.administrator? || @account_user.has_permission?('role_manage')
    end

    def show?
      index?
    end

    def create?
      @account_user.administrator? || @account_user.has_permission?('role_manage')
    end

    def update?
      create?
    end

    def destroy?
      create?
    end
  end
end
