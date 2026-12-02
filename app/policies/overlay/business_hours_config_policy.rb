# frozen_string_literal: true

# SECURITY: Security maintainer must review
module Overlay
  class BusinessHoursConfigPolicy < ApplicationPolicy
    def index?
      @account_user.administrator? || @account_user.has_permission?('sla_manage')
    end

    def show?
      index?
    end

    def create?
      index?
    end

    def update?
      index?
    end

    def destroy?
      index?
    end
  end
end
