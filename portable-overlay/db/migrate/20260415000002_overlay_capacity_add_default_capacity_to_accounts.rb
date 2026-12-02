# frozen_string_literal: true

class OverlayCapacityAddDefaultCapacityToAccounts < ActiveRecord::Migration[7.0]
  def change
    add_column :accounts, :default_agent_capacity, :integer, default: nil
  end
end
