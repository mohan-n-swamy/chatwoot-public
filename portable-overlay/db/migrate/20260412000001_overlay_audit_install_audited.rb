# frozen_string_literal: true

# === COMMUNITY OVERLAY: Audit Log ===
# Installs the `audits` table used by the `audited` gem.
# Based on audited v5.7 install generator output.
# Migration is idempotent -- skips if the table already exists.

class OverlayAuditInstallAudited < ActiveRecord::Migration[7.0]
  def self.up
    return if table_exists?(:audits)

    create_table :audits do |t|
      t.column :auditable_id, :bigint
      t.column :auditable_type, :string
      t.column :associated_id, :bigint
      t.column :associated_type, :string
      t.column :user_id, :bigint
      t.column :user_type, :string
      t.column :username, :string
      t.column :action, :string
      t.column :audited_changes, :jsonb
      t.column :version, :integer, default: 0
      t.column :comment, :string
      t.column :remote_address, :string
      t.column :request_uuid, :string
      t.column :created_at, :datetime
    end

    add_index :audits, [:auditable_type, :auditable_id, :version], name: 'auditable_index'
    add_index :audits, [:associated_type, :associated_id], name: 'associated_index'
    add_index :audits, [:user_id, :user_type], name: 'user_index'
    add_index :audits, :request_uuid
    add_index :audits, :created_at
  end

  def self.down
    drop_table :audits if table_exists?(:audits)
  end
end
