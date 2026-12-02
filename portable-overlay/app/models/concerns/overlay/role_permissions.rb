# frozen_string_literal: true

module Overlay
  module RolePermissions
    extend ActiveSupport::Concern

    # Returns true if the user has the given permission.
    #
    # Resolution order:
    #   1. administrator? (legacy role=1) -> ALL permissions, always. Short-circuit.
    #   2. agent (role=0) + custom_role_id set -> custom_role.permissions array.
    #   3. agent (role=0) + custom_role_id NULL -> DEFAULT_AGENT_PERMISSIONS.
    def has_permission?(permission)
      return true if administrator?

      if custom_role.present?
        custom_role.permissions.include?(permission.to_s)
      else
        Overlay::CustomRole::DEFAULT_AGENT_PERMISSIONS.include?(permission.to_s)
      end
    end

    # Returns true if the user has ANY of the given permissions.
    def has_any_permission?(*permissions)
      permissions.flatten.any? { |p| has_permission?(p) }
    end
  end
end
