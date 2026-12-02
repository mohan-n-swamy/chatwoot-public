# frozen_string_literal: true

module Api::V1::Accounts::Overlay
  class CapacityController < Api::V1::Accounts::BaseController
    before_action :authorize_request

    # GET /api/v1/accounts/:account_id/overlay/inboxes/:inbox_id/capacity
    def show
      handler = Overlay::AutoAssignment::CapacityAwareHandler.new(inbox: inbox)
      render json: { data: handler.capacity_report }
    end

    # PATCH /api/v1/accounts/:account_id/overlay/inboxes/:inbox_id/capacity
    # Body: { members: [{ user_id: 1, max_open_conversations: 10 }, ...] }
    def update
      ApplicationRecord.transaction do
        params[:members].each do |member_params|
          inbox_member = inbox.inbox_members.find_by!(user_id: member_params[:user_id])
          max = member_params[:max_open_conversations]

          if max.present? && max.to_i < 0
            render json: { error: 'max_open_conversations must be non-negative' },
                   status: :unprocessable_entity
            return
          end

          inbox_member.update!(max_open_conversations: max)
        end
      end
      head :ok
    end

    # GET /api/v1/accounts/:account_id/overlay/capacity_settings
    # Returns account-level default capacity.
    def account_settings
      render json: {
        data: {
          default_agent_capacity: Current.account.default_agent_capacity
        }
      }
    end

    # PUT /api/v1/accounts/:account_id/overlay/capacity_settings
    # Body: { default_agent_capacity: 15 }
    def update_account_settings
      capacity = params[:default_agent_capacity]

      if capacity.present? && capacity.to_i < 0
        render json: { error: 'default_agent_capacity must be non-negative' }, status: :unprocessable_entity
        return
      end

      Current.account.update!(default_agent_capacity: capacity)
      render json: {
        data: {
          default_agent_capacity: Current.account.default_agent_capacity
        }
      }
    end

    private

    def authorize_request
      authorize inbox, :update?, policy_class: Overlay::CapacitySettingPolicy
    end

    def inbox
      @inbox ||= Current.account.inboxes.find(params[:inbox_id])
    end
  end
end
