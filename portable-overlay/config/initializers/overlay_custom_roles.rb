# frozen_string_literal: true

# Overlay Custom Roles initializer
#
# Patches AccountUser and Account models to include custom role associations
# and the RolePermissions concern.
#
# This runs after Rails loads models, injecting the overlay's role system
# into Chatwoot's existing model layer without modifying upstream files.

Rails.application.config.to_prepare do
  # Add has_permission? and has_any_permission? to AccountUser
  AccountUser.include(Overlay::RolePermissions) unless AccountUser.include?(Overlay::RolePermissions)

  # Add custom_role belongs_to association
  unless AccountUser.reflect_on_association(:custom_role)
    AccountUser.belongs_to :custom_role,
                           class_name: 'Overlay::CustomRole',
                           optional: true
  end

  # Add overlay_custom_roles has_many to Account
  unless Account.reflect_on_association(:overlay_custom_roles)
    Account.has_many :overlay_custom_roles,
                     class_name: 'Overlay::CustomRole',
                     dependent: :destroy
  end
end
