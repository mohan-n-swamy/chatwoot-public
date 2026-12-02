# frozen_string_literal: true

class OverlayCustomRolesAddCustomRoleToAccountUsers < ActiveRecord::Migration[7.0]
  def change
    unless column_exists?(:account_users, :custom_role_id)
      add_column :account_users, :custom_role_id, :bigint
    end
    unless index_exists?(:account_users, :custom_role_id)
      add_index :account_users, :custom_role_id
    end
    unless foreign_key_exists?(:account_users, :overlay_custom_roles, column: :custom_role_id)
      add_foreign_key :account_users, :overlay_custom_roles, column: :custom_role_id
    end
  end
end
