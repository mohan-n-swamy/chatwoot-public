# frozen_string_literal: true

class OverlaySlaCreateSlaPolicyScopes < ActiveRecord::Migration[7.0]
  def change
    create_table :overlay_sla_policy_scopes do |t|
      t.references :sla_policy, null: false, foreign_key: { to_table: :overlay_sla_policies }
      t.string :scope_type, null: false  # "inbox", "team", "priority", "label"
      t.string :scope_value, null: false # the inbox_id, team_id, priority name, label name

      t.datetime :created_at, null: false
    end

    add_index :overlay_sla_policy_scopes, :sla_policy_id, name: 'index_overlay_sla_policy_scopes_on_sla_policy_id'
  end
end
