# frozen_string_literal: true

module Overlay
  class ScheduledRule < ApplicationRecord
    self.table_name = 'overlay_scheduled_rules'

    belongs_to :account
    has_many :scheduled_rule_executions,
             class_name: 'Overlay::ScheduledRuleExecution',
             dependent: :destroy

    validates :name, presence: true, uniqueness: { scope: :account_id }
    validates :conditions, presence: true
    validates :actions, presence: true
    validates :check_interval_minutes, presence: true,
              numericality: { greater_than_or_equal_to: 5, less_than_or_equal_to: 1440 }

    validate :conditions_format
    validate :actions_format

    scope :active, -> { where(enabled: true) }
    scope :due_for_evaluation, lambda {
      active.where(
        "last_evaluated_at IS NULL OR last_evaluated_at < NOW() - (check_interval_minutes || ' minutes')::interval"
      )
    }

    VALID_FIELDS = %w[
      status priority assignee_id team_id inbox_id label
      created_at last_activity_at first_reply_created_at
      waiting_since snoozed_until
    ].freeze

    VALID_OPERATORS = %w[
      equal_to not_equal_to is_present is_not_present
      contains not_contains older_than newer_than
    ].freeze

    VALID_ACTIONS = %w[
      assign_team assign_agent unassign_agent
      add_label remove_label
      change_status change_priority
      send_notification add_note send_webhook
    ].freeze

    private

    def conditions_format
      return if conditions.blank?

      unless conditions.is_a?(Array) && conditions.all? { |c| c.is_a?(Hash) }
        errors.add(:conditions, 'must be an array of condition objects')
        return
      end

      conditions.each_with_index do |cond, i|
        unless cond['field'].present?
          errors.add(:conditions, "condition #{i}: field is required")
        end
        unless VALID_OPERATORS.include?(cond['operator'])
          errors.add(:conditions, "condition #{i}: invalid operator '#{cond['operator']}'")
        end
        field = cond['field']
        unless VALID_FIELDS.include?(field) || field&.start_with?('custom_attributes.')
          errors.add(:conditions, "condition #{i}: invalid field '#{field}'")
        end
      end
    end

    def actions_format
      return if actions.blank?

      unless actions.is_a?(Array) && actions.all? { |a| a.is_a?(Hash) }
        errors.add(:actions, 'must be an array of action objects')
        return
      end

      actions.each_with_index do |act, i|
        unless VALID_ACTIONS.include?(act['action_type'])
          errors.add(:actions, "action #{i}: invalid action_type '#{act['action_type']}'")
        end
      end
    end
  end
end
