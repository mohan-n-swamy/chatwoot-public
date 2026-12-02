# frozen_string_literal: true

# Route reference for scheduled rules overlay.
# Splice this into config/routes.rb inside the accounts scope:
#
# === COMMUNITY OVERLAY: Scheduled Rules (start) ===
# namespace :overlay do
#   resources :scheduled_rules do
#     member do
#       post :toggle
#       post :execute_now
#     end
#   end
# end
# === COMMUNITY OVERLAY: Scheduled Rules (end) ===
