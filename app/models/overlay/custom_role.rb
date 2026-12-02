# frozen_string_literal: true

module Overlay
  class CustomRole < ApplicationRecord
    self.table_name = 'overlay_custom_roles'

    belongs_to :account
    has_many :account_users, foreign_key: :custom_role_id, dependent: :nullify

    validates :name, presence: true, uniqueness: { scope: :account_id }
    validates :permissions, presence: true

    # Audit trail (depends on audit-log overlay landing first)
    # audited only: [:name, :permissions], associated_with: :account

    VALID_PERMISSIONS = %w[
      conversation_read conversation_write conversation_manage
      contact_read contact_write contact_manage
      inbox_read inbox_manage
      team_read team_manage
      report_read report_manage
      automation_read automation_manage
      macro_read macro_manage
      canned_response_read canned_response_manage
      knowledge_base_read knowledge_base_manage
      agent_bot_read agent_bot_manage
      webhook_manage label_manage campaign_manage
      custom_attribute_manage account_manage billing_manage
      audit_log_read sla_manage role_manage
    ].freeze

    DEFAULT_AGENT_PERMISSIONS = %w[
      conversation_read conversation_write
      contact_read contact_write
      canned_response_read macro_read
      knowledge_base_read
    ].freeze

    # Seed definitions for default roles
    SEED_ROLES = {
      'agent' => DEFAULT_AGENT_PERMISSIONS,
      'admin' => VALID_PERMISSIONS,
      'billing_only' => %w[conversation_read contact_read report_read billing_manage],
      'escalation_lead' => %w[
        conversation_read conversation_write conversation_manage
        contact_read contact_write contact_manage
        team_read team_manage inbox_read
        canned_response_read canned_response_manage
        macro_read macro_manage report_read knowledge_base_read
      ],
      'auditor' => %w[conversation_read contact_read report_read audit_log_read]
    }.freeze

    validate :permissions_are_valid
    validate :permissions_not_empty

    private

    def permissions_are_valid
      invalid = permissions - VALID_PERMISSIONS
      errors.add(:permissions, "contain invalid values: #{invalid.join(', ')}") if invalid.any?
    end

    def permissions_not_empty
      errors.add(:permissions, 'must contain at least one permission') if permissions.empty?
    end
  end
end
