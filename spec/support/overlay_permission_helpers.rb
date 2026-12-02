# frozen_string_literal: true

# Helpers for the Overlay RBAC retrofit.
#
# The fork tightened several upstream policies (InboxPolicy, TeamPolicy,
# UserPolicy, AgentBotPolicy, TeamMemberPolicy): list/show actions that
# upstream granted to *every* account member now require an explicit
# permission (e.g. `inbox_read`, `team_read`, `account_manage`). This is the
# intended security contract — see spec/overlay/policies/*_policy_spec.rb.
#
# Upstream request specs that authenticate as a plain agent therefore need the
# agent to carry the required permission. This helper attaches an
# Overlay::CustomRole with the given permissions to the user's account_user,
# mirroring exactly how the overlay policy specs build a permissioned agent
# (`inbox_reader_au` etc.). It does NOT escalate to administrator, so the
# agent-scoped payload assertions (e.g. "only assigned inboxes") stay honest.
module OverlayPermissionHelpers
  # Grant `permissions` to `user` within `account` by assigning a custom role.
  def grant_overlay_permissions(user, account, *permissions)
    account_user = account.account_users.find_by(user: user)
    raise "user #{user.id} is not a member of account #{account.id}" if account_user.nil?

    role = Overlay::CustomRole.create!(
      account: account,
      name: "test_role_#{permissions.sort.join('_')}_#{SecureRandom.hex(4)}",
      permissions: permissions.flatten.map(&:to_s)
    )
    account_user.update!(custom_role_id: role.id)
    account_user
  end
end

RSpec.configure do |config|
  config.include OverlayPermissionHelpers
end
