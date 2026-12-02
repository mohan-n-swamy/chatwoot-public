# frozen_string_literal: true

class OverlayScheduledCreateRuleExecutions < ActiveRecord::Migration[7.0]
  def change
    create_table :overlay_scheduled_rule_executions do |t|
      t.bigint   :scheduled_rule_id,       null: false
      t.integer  :conversations_matched,   null: false, default: 0
      t.integer  :conversations_acted,     null: false, default: 0
      t.jsonb    :errors,                  default: []
      t.datetime :started_at,              null: false
      t.datetime :finished_at
      t.bigint   :account_id,             null: false

      t.timestamps
    end

    add_index :overlay_scheduled_rule_executions, :scheduled_rule_id,
              name: 'index_overlay_sre_on_scheduled_rule_id'
    add_index :overlay_scheduled_rule_executions, :account_id,
              name: 'index_overlay_sre_on_account_id'
    add_index :overlay_scheduled_rule_executions, :created_at,
              name: 'index_overlay_sre_on_created_at'
    add_foreign_key :overlay_scheduled_rule_executions, :overlay_scheduled_rules,
                    column: :scheduled_rule_id
    add_foreign_key :overlay_scheduled_rule_executions, :accounts
  end
end
