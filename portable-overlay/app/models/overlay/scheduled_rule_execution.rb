# frozen_string_literal: true

module Overlay
  class ScheduledRuleExecution < ApplicationRecord
    self.table_name = 'overlay_scheduled_rule_executions'

    belongs_to :scheduled_rule, class_name: 'Overlay::ScheduledRule'
    belongs_to :account
  end
end
