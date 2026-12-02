# frozen_string_literal: true

# Overlay SAML SSO routes
#
# Add these blocks to config/routes.rb:
#
# === COMMUNITY OVERLAY: SAML SSO (start) ===
#
# # SAML callback (OmniAuth — IdP posts here)
# devise_scope :user do
#   post '/auth/saml/callback', to: 'overlay/saml_callbacks#saml'
#   get  '/auth/saml/callback', to: 'overlay/saml_callbacks#saml'  # some IdPs use GET
# end
#
# # SAML initiation (login button redirects here)
# get '/auth/overlay_saml', to: 'overlay/saml_sessions#new'
#
# # SAML settings API (admin CRUD) — inside the accounts scope:
# namespace :overlay do
#   resource :saml_settings, only: [:show, :create, :update, :destroy] do
#     post :upload_metadata
#     get  :sp_metadata
#   end
# end
#
# === COMMUNITY OVERLAY: SAML SSO (end) ===
#
# Route summary:
#
#   POST   /auth/saml/callback                                     → overlay/saml_callbacks#saml
#   GET    /auth/saml/callback                                     → overlay/saml_callbacks#saml
#   GET    /auth/overlay_saml                                       → overlay/saml_sessions#new
#   GET    /api/v1/accounts/:account_id/overlay/saml_settings       → api/v1/accounts/overlay/saml_settings#show
#   POST   /api/v1/accounts/:account_id/overlay/saml_settings       → api/v1/accounts/overlay/saml_settings#create
#   PUT    /api/v1/accounts/:account_id/overlay/saml_settings       → api/v1/accounts/overlay/saml_settings#update
#   DELETE /api/v1/accounts/:account_id/overlay/saml_settings       → api/v1/accounts/overlay/saml_settings#destroy
#   POST   /api/v1/accounts/:account_id/overlay/saml_settings/upload_metadata
#   GET    /api/v1/accounts/:account_id/overlay/saml_settings/sp_metadata
