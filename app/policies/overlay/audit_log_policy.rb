# frozen_string_literal: true

module Overlay
  class AuditLogPolicy < ApplicationPolicy
    def index?
      @account_user.administrator?
    end

    def show?
      @account_user.administrator?
    end

    class Scope < ApplicationPolicy::Scope
      def resolve
        if @account_user.administrator?
          scope.all
        else
          scope.none
        end
      end
    end
  end
end
