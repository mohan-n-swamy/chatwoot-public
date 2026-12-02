# frozen_string_literal: true

# Rename columns that clash with ActiveRecord internal methods:
#   - overlay_saml_settings.default_role → sso_default_role
#   - overlay_scheduled_rule_executions.errors → execution_errors
class OverlayRenameDangerousAttributes < ActiveRecord::Migration[7.0]
  def change
    rename_column :overlay_saml_settings, :default_role, :sso_default_role
    rename_column :overlay_scheduled_rule_executions, :errors, :execution_errors
  end
end
