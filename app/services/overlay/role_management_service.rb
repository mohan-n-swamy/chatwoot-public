# frozen_string_literal: true

module Overlay
  class RoleManagementService
    # Assign a custom role to an account_user.
    # Only agents (role=0) can have custom roles; administrators always have full access.
    #
    # @param user [User] the user to assign the role to
    # @param role_name [String] name of the Overlay::CustomRole
    # @param account [Account] account scope
    # @return [AccountUser] the updated account_user
    # @raise [ActiveRecord::RecordNotFound] if role not found in this account
    # @raise [ArgumentError] if user is administrator
    def self.assign_role(user:, role_name:, account:)
      account_user = account.account_users.find_by!(user_id: user.id)
      raise ArgumentError, 'Cannot assign custom role to administrator' if account_user.administrator?

      custom_role = account.overlay_custom_roles.find_by!(name: role_name)
      account_user.update!(custom_role_id: custom_role.id)
      account_user
    end

    # Revoke the custom role from an account_user, reverting to default agent permissions.
    #
    # @param user [User] the user to revoke the role from
    # @param account [Account] account scope
    # @return [AccountUser] the updated account_user
    def self.revoke_role(user:, account:)
      account_user = account.account_users.find_by!(user_id: user.id)
      account_user.update!(custom_role_id: nil)
      account_user
    end

    # List all custom roles for an account.
    #
    # @param account [Account] account scope
    # @return [ActiveRecord::Relation<Overlay::CustomRole>]
    def self.list_roles(account:)
      account.overlay_custom_roles.order(:name)
    end

    # Resolved set of permissions for a user within an account.
    #
    # @param user [User] the user
    # @param account [Account] account scope
    # @return [Array<String>] list of permission strings
    def self.user_permissions(user:, account:)
      account_user = account.account_users.find_by!(user_id: user.id)

      if account_user.administrator?
        Overlay::CustomRole::VALID_PERMISSIONS.dup
      elsif account_user.custom_role.present?
        account_user.custom_role.permissions.dup
      else
        Overlay::CustomRole::DEFAULT_AGENT_PERMISSIONS.dup
      end
    end

    # Seed the default roles for an account.
    # Idempotent -- skips roles that already exist.
    #
    # @param account [Account] account scope
    # @return [Array<Overlay::CustomRole>] created roles
    def self.seed_default_roles(account:)
      Overlay::CustomRole::SEED_ROLES.map do |name, permissions|
        account.overlay_custom_roles.find_or_create_by!(name: name) do |role|
          role.permissions = permissions
          role.description = "Default #{name} role"
        end
      end
    end
  end
end
