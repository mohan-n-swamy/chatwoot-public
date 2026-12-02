# frozen_string_literal: true

class OverlaySsoCreateSamlSettings < ActiveRecord::Migration[7.0]
  def change
    create_table :overlay_saml_settings do |t|
      t.string  :sp_entity_id,            null: false
      t.string  :idp_sso_target_url,      null: false
      t.string  :idp_slo_target_url
      t.text    :idp_cert
      t.string  :idp_cert_fingerprint
      t.string  :name_identifier_format,  default: 'urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress'
      t.jsonb   :attribute_statements,    default: {}
      t.string  :default_role,            default: 'agent'
      t.boolean :auto_provision,          default: true
      t.boolean :enabled,                 default: false
      t.bigint  :account_id,             null: false

      t.timestamps
    end

    add_index :overlay_saml_settings, :account_id, unique: true
    add_foreign_key :overlay_saml_settings, :accounts
  end
end
