# frozen_string_literal: true

class OverlaySlaCreateAppliedSlas < ActiveRecord::Migration[7.0]
  def change
    create_table :overlay_applied_slas do |t|
      t.references :conversation, null: false, foreign_key: true, index: { unique: true, name: 'index_overlay_applied_slas_on_conversation_id' }
      t.references :sla_policy, null: false, foreign_key: { to_table: :overlay_sla_policies }
      t.integer :sla_status, null: false, default: 0 # enum: active(0), hit(1), missed(2)
      t.datetime :frt_due_at          # first response deadline (business-hours adjusted)
      t.datetime :frt_met_at          # when first response happened
      t.datetime :nrt_due_at          # next response deadline (recalculated per incoming msg)
      t.datetime :nrt_met_at          # latest next-response met timestamp
      t.datetime :rt_due_at           # resolution deadline
      t.datetime :rt_met_at           # when resolved
      t.datetime :paused_at           # when SLA timer paused (snooze/pending)
      t.integer :paused_duration_seconds, default: 0 # cumulative paused seconds
      t.references :account, null: false, foreign_key: true

      t.timestamps
    end

    add_index :overlay_applied_slas, :sla_status, name: 'index_overlay_applied_slas_on_sla_status'
    add_index :overlay_applied_slas, :frt_due_at, where: 'frt_met_at IS NULL', name: 'index_overlay_applied_slas_on_frt_due_at'
    add_index :overlay_applied_slas, :rt_due_at, where: 'rt_met_at IS NULL', name: 'index_overlay_applied_slas_on_rt_due_at'
  end
end
