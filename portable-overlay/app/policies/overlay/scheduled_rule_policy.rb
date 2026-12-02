# frozen_string_literal: true

# SECURITY: Security maintainer must review
module Overlay
  class ScheduledRulePolicy < ApplicationPolicy
    def index?
      @account_user.administrator? || @account_user.has_permission?('automation_manage')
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

    def toggle?
      index?
    end

    def execute_now?
      @account_user.administrator? # only full admin, not automation_manage
    end
  end
end
