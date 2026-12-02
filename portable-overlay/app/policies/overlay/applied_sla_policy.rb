# frozen_string_literal: true

# SECURITY: Security maintainer must review
module Overlay
  class AppliedSlaPolicy < ApplicationPolicy
    def show?
      true # any authenticated agent can see SLA status
    end

    def index?
      @account_user.administrator? || @account_user.has_permission?('report_read')
    end
  end
end
