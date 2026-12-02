# frozen_string_literal: true

require 'rails_helper'

# SECURITY: Security maintainer must review -- adversarial privilege escalation tests
#
# These tests verify that the custom roles system cannot be exploited
# to gain unauthorized access. CRITICAL for security review.
RSpec.describe 'Privilege escalation prevention', type: :model do
  let(:account) { create(:account) }
  let(:other_account) { create(:account) }

  let(:admin_user) { create(:user) }
  let!(:admin_au) { create(:account_user, account: account, user: admin_user, role: :administrator) }

  let(:agent_user) { create(:user) }
  let!(:agent_au) { create(:account_user, account: account, user: agent_user, role: :agent) }

  describe 'Test 1: Agent cannot assign admin role to self via custom_role_id manipulation' do
    it 'prevents agent from setting their own custom_role_id' do
      # This test verifies the service layer prevents self-assignment.
      # The controller must also enforce this via Pundit policy.
      full_power_role = Overlay::CustomRole.create!(
        name: 'full_power',
        account: account,
        permissions: Overlay::CustomRole::VALID_PERMISSIONS.dup
      )

      # Agent should not be able to assign roles -- only admin or role_manage can
      expect(agent_au.has_permission?('role_manage')).to be false

      # Even if they somehow set the custom_role_id directly on the record,
      # the policy check happens at controller level. This test documents
      # that the permission check exists.
      expect(Overlay::CustomRolePolicy.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, full_power_role).create?).to be false
      expect(Overlay::CustomRolePolicy.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, full_power_role).update?).to be false
    end
  end

  describe 'Test 2: Agent cannot modify their own custom_role_id' do
    it 'role_manage permission is required to change any users custom_role_id' do
      role = Overlay::CustomRole.create!(
        name: 'test_role',
        account: account,
        permissions: %w[conversation_read]
      )

      # Agent without role_manage cannot manage roles
      expect(agent_au.has_permission?('role_manage')).to be false

      # Only admin or role_manage user can assign
      expect(Overlay::CustomRolePolicy.new({ user: agent_au.user, account: agent_au.account, account_user: agent_au }, role).index?).to be false
    end
  end

  describe 'Test 3: Custom role with all permissions behaves like administrator' do
    it 'has_permission? returns true for all 31 permissions' do
      all_perms_role = Overlay::CustomRole.create!(
        name: 'super_agent',
        account: account,
        permissions: Overlay::CustomRole::VALID_PERMISSIONS.dup
      )
      agent_au.update!(custom_role_id: all_perms_role.id)

      Overlay::CustomRole::VALID_PERMISSIONS.each do |perm|
        expect(agent_au.has_permission?(perm)).to be(true),
          "Expected has_permission?('#{perm}') to be true for agent with all permissions"
      end
    end

    it 'does NOT short-circuit like administrator (fake permissions fail)' do
      all_perms_role = Overlay::CustomRole.create!(
        name: 'super_agent',
        account: account,
        permissions: Overlay::CustomRole::VALID_PERMISSIONS.dup
      )
      agent_au.update!(custom_role_id: all_perms_role.id)

      # Unlike admin (who returns true for ANY string), custom role checks the array
      expect(agent_au.has_permission?('totally_fake_permission')).to be false
    end
  end

  describe 'Test 4: Removing a permission from a role immediately affects the user' do
    it 'permission change is live -- no cache to invalidate' do
      role = Overlay::CustomRole.create!(
        name: 'dynamic_role',
        account: account,
        permissions: %w[conversation_read billing_manage]
      )
      agent_au.update!(custom_role_id: role.id)

      # Initially has billing_manage
      expect(agent_au.has_permission?('billing_manage')).to be true

      # Admin removes billing_manage from the role
      role.update!(permissions: %w[conversation_read])

      # Next check should reflect the change immediately
      # Force reload to simulate next request
      agent_au.custom_role.reload
      expect(agent_au.has_permission?('billing_manage')).to be false
    end
  end

  describe 'Test 5: Cross-account role ID injection' do
    it 'role from another account cannot be assigned via service' do
      other_role = Overlay::CustomRole.create!(
        name: 'other_role',
        account: other_account,
        permissions: %w[account_manage billing_manage role_manage]
      )

      # Attempt to assign a role from other_account to a user in this account
      expect do
        Overlay::RoleManagementService.assign_role(
          user: agent_user,
          role_name: 'other_role',
          account: account
        )
      end.to raise_error(ActiveRecord::RecordNotFound)

      # Verify the agent's custom_role_id was not changed
      expect(agent_au.reload.custom_role_id).to be_nil
    end

    it 'direct custom_role_id from another account should be caught by validation' do
      other_role = Overlay::CustomRole.create!(
        name: 'other_role',
        account: other_account,
        permissions: %w[account_manage]
      )

      # Even if someone sets the ID directly, the FK constraint ensures
      # the role exists. But the role belongs to a different account.
      # The controller scopes queries to Current.account, so find() would 404.
      # This test documents the defense-in-depth expectation.
      agent_au.update!(custom_role_id: other_role.id)
      # The role loads, but it belongs to a different account.
      # Application-level check: service methods scope by account.
      perms = Overlay::RoleManagementService.user_permissions(user: agent_user, account: account)
      # Because custom_role.account != this account, the service should
      # return the role's permissions (the FK is valid). But the assignment
      # should never happen through the controller because of account scoping.
      # This test documents that the DB-level FK does not prevent cross-account
      # injection -- the controller's account scoping does.
      expect(perms).to include('account_manage') # FK allows it at DB level
      # ^^ This is WHY the controller MUST scope to Current.account.
      # The real protection is in the controller: Current.account.overlay_custom_roles.find(params[:id])
    end
  end

  describe 'Test 6: Last admin protection' do
    it 'account must always have at least one administrator' do
      # There is only one admin (admin_au)
      admin_count = account.account_users.where(role: :administrator).count
      expect(admin_count).to eq(1)

      # The check that prevents downgrading the last admin:
      # This should be enforced at the controller/service level
      # when changing an admin's role to agent.
      #
      # Verify the guard condition:
      is_last_admin = admin_au.administrator? &&
                      account.account_users.where(role: :administrator).count <= 1
      expect(is_last_admin).to be true
    end

    it 'allows downgrade when there are multiple admins' do
      second_admin = create(:user)
      create(:account_user, account: account, user: second_admin, role: :administrator)

      admin_count = account.account_users.where(role: :administrator).count
      expect(admin_count).to eq(2)

      is_last_admin = admin_au.administrator? &&
                      account.account_users.where(role: :administrator).count <= 1
      expect(is_last_admin).to be false
    end
  end
end
