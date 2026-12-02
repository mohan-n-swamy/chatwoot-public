# frozen_string_literal: true

class OverlayCapacityAddMaxOpenToInboxMembers < ActiveRecord::Migration[7.0]
  def change
    add_column :inbox_members, :max_open_conversations, :integer, default: nil
  end
end
