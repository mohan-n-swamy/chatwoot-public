# frozen_string_literal: true

class OverlaySlaCreateBusinessHoursConfigs < ActiveRecord::Migration[7.0]
  def change
    create_table :overlay_business_hours_configs do |t|
      t.string :name, null: false
      t.string :timezone, null: false # IANA (e.g., "Asia/Kolkata")
      t.jsonb :schedule, null: false  # { "0": null, "1": {"open":"09:00","close":"18:00"}, ... }
      t.date :holidays, array: true, default: [] # dates when office is closed
      t.references :account, null: false, foreign_key: true

      t.timestamps
    end

    add_index :overlay_business_hours_configs, :account_id, name: 'index_overlay_bh_configs_on_account_id'

    # Add FK from sla_policies to business_hours_configs
    add_foreign_key :overlay_sla_policies, :overlay_business_hours_configs,
                    column: :business_hours_config_id, name: 'fk_overlay_sla_policies_bh_config'
  end
end
