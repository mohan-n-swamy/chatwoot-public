# frozen_string_literal: true

module Api::V1::Accounts::Overlay
  class SamlSettingsController < Api::V1::Accounts::BaseController
    before_action :authorize_request

    def show
      setting = Current.account.overlay_saml_setting
      if setting
        render json: setting_response(setting)
      else
        render json: { data: nil }
      end
    end

    def create
      setting = Current.account.build_overlay_saml_setting(saml_setting_params)
      setting.save!
      render json: setting_response(setting), status: :created
    end

    def update
      setting = Current.account.overlay_saml_setting
      setting.update!(saml_setting_params)
      render json: setting_response(setting)
    end

    def destroy
      Current.account.overlay_saml_setting&.destroy!
      head :ok
    end

    def upload_metadata
      return render json: { error: 'File is required' }, status: :unprocessable_entity if params[:file].blank?
      return render json: { error: 'File too large' }, status: :unprocessable_entity if params[:file].size > 1.megabyte

      begin
        xml = params[:file].read
        parsed = Overlay::SamlMetadataParser.new(xml).parse
        render json: { data: parsed }
      rescue ArgumentError
        render json: { error: 'Invalid XML metadata' }, status: :unprocessable_entity
      end
    end

    def sp_metadata
      setting = Current.account.overlay_saml_setting
      # Return SP metadata XML for admin to upload to their IdP
      render xml: generate_sp_metadata(setting)
    end

    private

    def authorize_request
      authorize Overlay::SamlSetting
    end

    def saml_setting_params
      params.require(:saml_setting).permit(
        :sp_entity_id, :idp_sso_target_url, :idp_slo_target_url,
        :idp_cert, :idp_cert_fingerprint, :name_identifier_format,
        :sso_default_role, :auto_provision, :enabled,
        attribute_statements: {}
      )
    end

    # SECURITY: Never expose idp_cert in API responses
    def setting_response(setting)
      {
        data: setting.as_json(except: [:idp_cert]).merge(
          idp_cert_present: setting.idp_cert.present?
        )
      }
    end

    def generate_sp_metadata(setting)
      return '' unless setting

      <<~XML
        <?xml version="1.0" encoding="UTF-8"?>
        <md:EntityDescriptor xmlns:md="urn:oasis:names:tc:SAML:2.0:metadata"
          entityID="#{setting.sp_entity_id}">
          <md:SPSSODescriptor
            AuthnRequestsSigned="false"
            WantAssertionsSigned="true"
            protocolSupportEnumeration="urn:oasis:names:tc:SAML:2.0:protocol">
            <md:NameIDFormat>#{setting.name_identifier_format}</md:NameIDFormat>
            <md:AssertionConsumerService
              Binding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST"
              Location="#{setting.sp_entity_id}/auth/saml/callback"
              index="1"
              isDefault="true"/>
          </md:SPSSODescriptor>
        </md:EntityDescriptor>
      XML
    end
  end
end
