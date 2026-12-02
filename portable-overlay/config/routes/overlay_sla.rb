# frozen_string_literal: true

# Route snippet to splice into Chatwoot fork's config/routes.rb
# inside the accounts scope block.
#
# === COMMUNITY OVERLAY: SLA Engine (start) ===
# namespace :overlay do
#   resources :sla_policies do
#     resources :sla_policy_scopes, only: [:index, :create, :destroy], module: :sla_policies
#   end
#   resources :business_hours_configs
#   resources :applied_slas, only: [:index, :show]
#   resources :conversations, only: [] do
#     resource :applied_sla, only: [:show], module: :conversations
#   end
# end
# === COMMUNITY OVERLAY: SLA Engine (end) ===
