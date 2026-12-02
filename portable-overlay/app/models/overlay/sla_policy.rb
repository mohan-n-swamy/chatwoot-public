# frozen_string_literal: true

module Overlay
  class SlaPolicy < ApplicationRecord
    self.table_name = 'overlay_sla_policies'

    belongs_to :account
    belongs_to :business_hours_config, class_name: 'Overlay::BusinessHoursConfig', optional: true
    has_many :sla_policy_scopes, class_name: 'Overlay::SlaPolicyScope', dependent: :destroy
    has_many :applied_slas, class_name: 'Overlay::AppliedSla', dependent: :restrict_with_error

    validates :name, presence: true, uniqueness: { scope: :account_id }
    validates :first_response_time_threshold, numericality: { greater_than: 0 }, allow_nil: true
    validates :next_response_time_threshold, numericality: { greater_than: 0 }, allow_nil: true
    validates :resolution_time_threshold, numericality: { greater_than: 0 }, allow_nil: true
    validate :at_least_one_threshold

    audited only: %i[name first_response_time_threshold next_response_time_threshold
                     resolution_time_threshold active priority], associated_with: :account

    accepts_nested_attributes_for :sla_policy_scopes, allow_destroy: true

    scope :active, -> { where(active: true) }
    scope :by_priority, -> { order(priority: :desc) }

    def self.matching_policy_for(conversation)
      active.by_priority.includes(:sla_policy_scopes).detect { |policy| policy.matches_conversation?(conversation) }
    end

    def matches_conversation?(conversation)
      return true if sla_policy_scopes.empty?

      sla_policy_scopes.all? do |scope|
        case scope.scope_type
        when 'inbox'    then conversation.inbox_id.to_s == scope.scope_value
        when 'team'     then conversation.team_id.to_s == scope.scope_value
        when 'priority' then conversation.priority.to_s == scope.scope_value
        when 'label'    then conversation.label_list.include?(scope.scope_value)
        else false
        end
      end
    end

    private

    def at_least_one_threshold
      if first_response_time_threshold.nil? && next_response_time_threshold.nil? && resolution_time_threshold.nil?
        errors.add(:base, 'At least one SLA threshold must be set')
      end
    end
  end
end
