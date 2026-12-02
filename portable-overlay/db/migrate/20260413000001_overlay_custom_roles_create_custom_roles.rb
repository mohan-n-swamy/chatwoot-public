# frozen_string_literal: true

class OverlayCustomRolesCreateCustomRoles < ActiveRecord::Migration[7.0]
  def change
    create_table :overlay_custom_roles do |t|
      t.string :name, null: false
      t.text :description
      t.string :permissions, array: true, null: false, default: []
      t.references :account, null: false, foreign_key: true
      t.timestamps
    end

    add_index :overlay_custom_roles, [:account_id, :name], unique: true
  end
end
