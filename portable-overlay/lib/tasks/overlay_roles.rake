# frozen_string_literal: true

namespace :overlay do
  desc 'Seed default custom roles for all accounts'
  task seed_roles: :environment do
    Account.find_each do |account|
      Overlay::RoleManagementService.seed_default_roles(account: account)
      puts "Seeded Overlay custom roles for account ##{account.id} (#{account.name})"
    end
  end
end
