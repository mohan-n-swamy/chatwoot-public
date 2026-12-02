# frozen_string_literal: true

# === COMMUNITY OVERLAY: Capacity Routing Routes ===
#
# Add this block inside config/routes.rb within the authenticated accounts scope:
#
#   namespace :overlay do
#     resources :inboxes, only: [] do
#       resource :capacity, only: [:show, :update], controller: 'capacity'
#     end
#
#     # Account-level capacity defaults
#     get  'capacity_settings', to: 'capacity#account_settings'
#     put  'capacity_settings', to: 'capacity#update_account_settings'
#   end
#
# This produces the following routes:
#
#   GET    /api/v1/accounts/:account_id/overlay/inboxes/:inbox_id/capacity
#   PATCH  /api/v1/accounts/:account_id/overlay/inboxes/:inbox_id/capacity
#   GET    /api/v1/accounts/:account_id/overlay/capacity_settings
#   PUT    /api/v1/accounts/:account_id/overlay/capacity_settings
