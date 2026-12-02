# frozen_string_literal: true

# Seeds default Overlay custom roles for all existing accounts.
# Idempotent -- safe to run multiple times.
#
# Usage:
#   rails runner db/seeds/overlay_custom_roles.rb
#   OR
#   rake overlay:seed_roles

Account.find_each do |account|
  Overlay::RoleManagementService.seed_default_roles(account: account)
  puts "Seeded Overlay custom roles for account ##{account.id} (#{account.name})"
end
