# frozen_string_literal: true

module Overlay
  class SlaPolicyScope < ApplicationRecord
    self.table_name = 'overlay_sla_policy_scopes'

    belongs_to :sla_policy, class_name: 'Overlay::SlaPolicy'

    validates :scope_type, presence: true, inclusion: { in: %w[inbox team priority label] }
    validates :scope_value, presence: true
  end
end
