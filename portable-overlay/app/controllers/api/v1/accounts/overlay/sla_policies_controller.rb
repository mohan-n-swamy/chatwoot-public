# frozen_string_literal: true

module Api::V1::Accounts::Overlay
  class SlaPoliciesController < Api::V1::Accounts::BaseController
    before_action :authorize_request
    before_action :set_sla_policy, only: %i[show update destroy]

    def index
      @policies = Current.account.overlay_sla_policies.includes(:sla_policy_scopes, :business_hours_config)
      render json: { data: @policies.as_json(include: :sla_policy_scopes) }
    end

    def show
      render json: { data: @sla_policy.as_json(include: :sla_policy_scopes) }
    end

    def create
      @sla_policy = Current.account.overlay_sla_policies.new(sla_policy_params)
      if @sla_policy.save
        render json: { data: @sla_policy.as_json(include: :sla_policy_scopes) }, status: :created
      else
        render json: { errors: @sla_policy.errors }, status: :unprocessable_entity
      end
    end

    def update
      if @sla_policy.update(sla_policy_params)
        render json: { data: @sla_policy.as_json(include: :sla_policy_scopes) }
      else
        render json: { errors: @sla_policy.errors }, status: :unprocessable_entity
      end
    end

    def destroy
      @sla_policy.destroy!
      head :no_content
    end

    private

    def authorize_request
      authorize Overlay::SlaPolicy
    end

    def set_sla_policy
      @sla_policy = Current.account.overlay_sla_policies.find(params[:id])
    end

    def sla_policy_params
      params.require(:sla_policy).permit(
        :name, :description, :first_response_time_threshold,
        :next_response_time_threshold, :resolution_time_threshold,
        :priority, :active, :business_hours_config_id,
        sla_policy_scopes_attributes: %i[id scope_type scope_value _destroy]
      )
    end
  end
end
