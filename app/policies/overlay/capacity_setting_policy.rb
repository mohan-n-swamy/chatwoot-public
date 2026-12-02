# frozen_string_literal: true

module Overlay
  class CapacitySettingPolicy < ApplicationPolicy
    # SECURITY: Security maintainer must review
    #
    # Capacity settings are admin-only or require inbox_manage permission.
    # Uses the same authorization surface as InboxPolicy#update? —
    # if you can manage the inbox, you can manage its capacity settings.

    def update?
      admin_or_has_permission?('inbox_manage')
    end

    def show?
      admin_or_has_permission?('inbox_manage')
    end

    private

    def admin_or_has_permission?(permission)
      return true if @account_user&.administrator?

      @account_user&.has_permission?(permission)
    rescue NoMethodError
      # has_permission? not yet available (custom roles not loaded) — fall back to admin check
      @account_user&.administrator? || false
    end
  end
end
