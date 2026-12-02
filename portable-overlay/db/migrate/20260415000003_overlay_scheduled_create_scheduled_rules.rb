# frozen_string_literal: true

class OverlayScheduledCreateScheduledRules < ActiveRecord::Migration[7.0]
  def change
    create_table :overlay_scheduled_rules do |t|
      t.string  :name,                     null: false
      t.text    :description
      t.jsonb   :conditions,               null: false, default: []
      t.jsonb   :actions,                   null: false, default: []
      t.integer :check_interval_minutes,    null: false, default: 15
      t.boolean :enabled,                   null: false, default: true
      t.datetime :last_evaluated_at
      t.integer :last_match_count,          default: 0
      t.bigint  :account_id,               null: false

      t.timestamps
    end

    add_index :overlay_scheduled_rules, :account_id
    add_index :overlay_scheduled_rules, [:account_id, :enabled]
    add_foreign_key :overlay_scheduled_rules, :accounts
  end
end
