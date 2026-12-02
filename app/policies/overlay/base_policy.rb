# frozen_string_literal: true

# SECURITY: Security maintainer must review
#
# Overlay::BasePolicy extends ApplicationPolicy with custom role permission checks.
# Overlay policies can inherit from this to get the standard pattern:
#   administrator? short-circuit || has_permission?(required_permission)
#
# This does NOT modify the upstream ApplicationPolicy. Overlay-only policies
# that need permission checks should inherit from this class.
module Overlay
  class BasePolicy < ApplicationPolicy
    private

    # Helper: returns true if user is admin OR has the specified permission.
    # Always check administrator? first (short-circuit, no DB lookup).
    def admin_or_permission?(permission)
      @account_user.administrator? || @account_user.has_permission?(permission)
    end

    # Helper: returns true if user is admin OR has ANY of the specified permissions.
    def admin_or_any_permission?(*permissions)
      @account_user.administrator? || @account_user.has_any_permission?(*permissions)
    end
  end
end
