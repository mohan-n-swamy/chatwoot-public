# frozen_string_literal: true

# Overlay Custom Roles routes
#
# Add this block inside the accounts scope in config/routes.rb:
#
#   # === COMMUNITY OVERLAY: Custom Roles (start) ===
#   namespace :overlay do
#     resources :custom_roles, only: [:index, :show, :create, :update, :destroy]
#   end
#   # === COMMUNITY OVERLAY: Custom Roles (end) ===
#
# This file documents the routes for reference. The actual route registration
# happens in config/routes.rb within the accounts namespace scope:
#
#   GET    /api/v1/accounts/:account_id/overlay/custom_roles
#   GET    /api/v1/accounts/:account_id/overlay/custom_roles/:id
#   POST   /api/v1/accounts/:account_id/overlay/custom_roles
#   PATCH  /api/v1/accounts/:account_id/overlay/custom_roles/:id
#   DELETE /api/v1/accounts/:account_id/overlay/custom_roles/:id
