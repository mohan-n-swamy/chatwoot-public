# frozen_string_literal: true

module Api::V1::Accounts::Overlay
  class AuditLogsController < Api::V1::Accounts::BaseController
    before_action :check_authorization

    ALLOWED_AUDITABLE_TYPES = %w[
      Account User AccountUser Inbox InboxMember Team TeamMember
      Macro AutomationRule AgentBot Webhook CannedResponse
      CustomAttributeDefinition
    ].freeze

    def index
      @audit_logs = filtered_audit_logs.page(params[:page]).per(25)
      render json: {
        data: @audit_logs.map { |a| serialize_audit(a) },
        meta: {
          page: @audit_logs.current_page,
          total_pages: @audit_logs.total_pages,
          total_count: @audit_logs.total_count
        }
      }
    end

    def show
      @audit = account_scoped_audits.find(params[:id])
      render json: { data: serialize_audit(@audit) }
    end

    private

    def check_authorization
      authorize :audit_log, policy_class: Overlay::AuditLogPolicy
    end

    def account_scoped_audits
      Audited::Audit
        .where(auditable_type: ALLOWED_AUDITABLE_TYPES)
        .where(account_scope_condition)
    end

    def filtered_audit_logs
      scope = account_scoped_audits.order(created_at: :desc)
      scope = scope.where(auditable_type: params[:auditable_type]) if params[:auditable_type].present?
      scope = scope.where(user_id: params[:user_id]) if params[:user_id].present?
      scope = scope.where(action: params[:action_type]) if params[:action_type].present?
      scope = scope.where(created_at: date_range) if params[:since].present? || params[:until].present?
      scope
    end

    def account_scope_condition
      # Auditable records that belong to the current account.
      # For Account model, auditable_id IS the account_id.
      # For associated models, the associated_id points to the account.
      # Union approach: direct account match OR associated account match.
      Audited::Audit.arel_table[:auditable_type].eq('Account')
        .and(Audited::Audit.arel_table[:auditable_id].eq(Current.account.id))
        .or(
          Audited::Audit.arel_table[:associated_type].eq('Account')
            .and(Audited::Audit.arel_table[:associated_id].eq(Current.account.id))
        )
    end

    def date_range
      start_date = params[:since] ? Time.zone.parse(params[:since]) : 90.days.ago
      end_date = params[:until] ? Time.zone.parse(params[:until]) : Time.zone.now
      start_date..end_date
    end

    def serialize_audit(audit)
      {
        id: audit.id,
        auditable_type: audit.auditable_type,
        auditable_id: audit.auditable_id,
        auditable_name: audit.auditable&.try(:name) || audit.auditable&.try(:short_code) || "#{audit.auditable_type}##{audit.auditable_id}",
        user: audit.user ? { id: audit.user.id, name: audit.user.name } : { id: nil, name: 'System' },
        action: audit.action,
        audited_changes: audit.audited_changes,
        version: audit.version,
        remote_address: audit.remote_address,
        request_uuid: audit.request_uuid,
        created_at: audit.created_at.iso8601
      }
    end
  end
end
