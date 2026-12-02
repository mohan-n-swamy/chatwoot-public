# frozen_string_literal: true

module Api::V1::Accounts::Overlay
  class ScheduledRulesController < Api::V1::Accounts::BaseController
    before_action :authorize_request
    before_action :set_rule, only: [:show, :update, :destroy, :toggle, :execute_now]

    def index
      rules = Current.account.overlay_scheduled_rules.order(created_at: :desc)
      render json: { data: rules }
    end

    def show
      executions = @rule.scheduled_rule_executions
                        .order(created_at: :desc)
                        .limit(20)
      render json: { data: @rule, executions: executions }
    end

    def create
      rule = Current.account.overlay_scheduled_rules.new(scheduled_rule_params)
      rule.save!
      render json: { data: rule }, status: :created
    end

    def update
      @rule.update!(scheduled_rule_params)
      render json: { data: @rule }
    end

    def destroy
      @rule.destroy!
      head :ok
    end

    def toggle
      @rule.update!(enabled: !@rule.enabled)
      render json: { data: @rule }
    end

    def execute_now
      # Admin-only: run the rule immediately
      Overlay::ScheduledRules::EvaluateService.new.send(:evaluate_rule, @rule)
      @rule.reload
      render json: { data: @rule, message: "Rule executed. Matched: #{@rule.last_match_count}" }
    end

    private

    def authorize_request
      authorize Overlay::ScheduledRule
    end

    def set_rule
      @rule = Current.account.overlay_scheduled_rules.find(params[:id])
    end

    def scheduled_rule_params
      params.require(:scheduled_rule).permit(
        :name, :description, :check_interval_minutes, :enabled,
        conditions: [:field, :operator, :value, :unit],
        actions: [:action_type, :value, value: {}]
      )
    end
  end
end
