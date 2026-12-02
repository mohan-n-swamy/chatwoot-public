# frozen_string_literal: true

module Api::V1::Accounts::Overlay
  class BusinessHoursConfigsController < Api::V1::Accounts::BaseController
    before_action :authorize_request
    before_action :set_config, only: %i[show update destroy]

    def index
      @configs = Current.account.overlay_business_hours_configs
      render json: { data: @configs }
    end

    def show
      render json: { data: @config }
    end

    def create
      @config = Current.account.overlay_business_hours_configs.new(config_params)
      if @config.save
        render json: { data: @config }, status: :created
      else
        render json: { errors: @config.errors }, status: :unprocessable_entity
      end
    end

    def update
      if @config.update(config_params)
        render json: { data: @config }
      else
        render json: { errors: @config.errors }, status: :unprocessable_entity
      end
    end

    def destroy
      @config.destroy!
      head :no_content
    end

    private

    def authorize_request
      authorize Overlay::BusinessHoursConfig
    end

    def set_config
      @config = Current.account.overlay_business_hours_configs.find(params[:id])
    end

    def config_params
      params.require(:business_hours_config).permit(
        :name, :timezone,
        schedule: {},
        holidays: []
      )
    end
  end
end
