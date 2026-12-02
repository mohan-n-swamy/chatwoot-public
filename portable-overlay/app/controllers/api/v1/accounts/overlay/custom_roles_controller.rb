# frozen_string_literal: true

module Api::V1::Accounts::Overlay
  class CustomRolesController < Api::V1::Accounts::BaseController
    before_action :authorize_request
    before_action :set_custom_role, only: [:show, :update, :destroy]

    def index
      @roles = Current.account.overlay_custom_roles
      render json: { data: @roles }
    end

    def show
      render json: { data: @custom_role }
    end

    def create
      @custom_role = Current.account.overlay_custom_roles.new(custom_role_params)
      if @custom_role.save
        render json: { data: @custom_role }, status: :created
      else
        render json: { errors: @custom_role.errors }, status: :unprocessable_entity
      end
    end

    def update
      if @custom_role.update(custom_role_params)
        render json: { data: @custom_role }
      else
        render json: { errors: @custom_role.errors }, status: :unprocessable_entity
      end
    end

    def destroy
      @custom_role.destroy!
      head :no_content
    end

    private

    def authorize_request
      authorize ::Overlay::CustomRole
    end

    def set_custom_role
      @custom_role = Current.account.overlay_custom_roles.find(params[:id])
    end

    def custom_role_params
      params.require(:custom_role).permit(:name, :description, permissions: [])
    end
  end
end
