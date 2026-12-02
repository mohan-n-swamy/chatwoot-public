# frozen_string_literal: true

class OverlaySlaCreateSlaEvents < ActiveRecord::Migration[7.0]
  def change
    create_table :overlay_sla_events do |t|
      t.references :applied_sla, null: false, foreign_key: { to_table: :overlay_applied_slas }
      t.integer :event_type, null: false # enum: frt_met(0)..resumed(7)
      t.jsonb :meta, default: {}
      t.references :account, null: false, foreign_key: true

      t.datetime :created_at, null: false
    end

    add_index :overlay_sla_events, :event_type, name: 'index_overlay_sla_events_on_event_type'
  end
end
