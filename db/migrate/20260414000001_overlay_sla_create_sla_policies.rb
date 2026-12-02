# frozen_string_literal: true

class OverlaySlaCreateSlaPolicies < ActiveRecord::Migration[7.0]
  def change
    create_table :overlay_sla_policies do |t|
      t.string :name, null: false
      t.text :description
      t.integer :first_response_time_threshold # seconds, nil = not tracked
      t.integer :next_response_time_threshold  # seconds, nil = not tracked
      t.integer :resolution_time_threshold     # seconds, nil = not tracked
      t.integer :priority, default: 0          # higher number = overrides lower
      t.boolean :active, default: true
      t.bigint :business_hours_config_id       # FK -> overlay_business_hours_configs, nil = 24/7
      t.references :account, null: false, foreign_key: true

      t.timestamps
    end

    add_index :overlay_sla_policies, %i[account_id active], name: 'index_overlay_sla_policies_on_account_id_and_active'
    add_index :overlay_sla_policies, :priority, name: 'index_overlay_sla_policies_on_priority'
  end
end
