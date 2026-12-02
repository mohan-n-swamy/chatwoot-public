# frozen_string_literal: true

# === COMMUNITY OVERLAY: Audit Log (start) ===
# Paste this block inside config/routes.rb, within the existing:
#   namespace :api, defaults: { format: 'json' } do
#     namespace :v1 do
#       resources :accounts, only: [...] do
#         scope module: :accounts do
#           ...
#           # <<< INSERT HERE >>>
#         end
#       end
#     end
#   end
#
# Resulting paths:
#   GET /api/v1/accounts/:account_id/overlay/audit_logs      => Api::V1::Accounts::Overlay::AuditLogsController#index
#   GET /api/v1/accounts/:account_id/overlay/audit_logs/:id  => Api::V1::Accounts::Overlay::AuditLogsController#show
#
# Query params for index: auditable_type, user_id, action_type, since, until, page

namespace :overlay do
  resources :audit_logs, only: [:index, :show]
end
# === COMMUNITY OVERLAY: Audit Log (end) ===
