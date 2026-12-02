# frozen_string_literal: true

require 'rails_helper'

# SECURITY: Security maintainer must review -- tests for Overlay permission retrofit on AssignmentPolicy (inbox assignment policies)
# Note: The spec says this file is assignment_policy_policy per naming in upstream
RSpec.describe 'AssignmentPolicy (inbox auto-assignment)', type: :policy do
  let(:account) { create(:account) }

  let(:admin_au) { create(:account_user, account: account, user: create(:user), role: :administrator) }
  let(:agent_au) { create(:account_user, account: account, user: create(:user), role: :agent) }

  let(:inbox_manager_role) do
    Overlay::CustomRole.create!(name: 'inbox_manager', account: account, permissions: %w[inbox_manage conversation_read])
  end
  let(:inbox_manager_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: inbox_manager_role.id)
    au
  end

  let(:other_role) do
    Overlay::CustomRole.create!(name: 'other', account: account, permissions: %w[conversation_read contact_read])
  end
  let(:other_au) do
    au = create(:account_user, account: account, user: create(:user), role: :agent)
    au.update!(custom_role_id: other_role.id)
    au
  end

  # Assignment policies are gated by inbox_manage
  describe 'permission checks' do
    it 'administrator has inbox_manage permission' do
      expect(admin_au.has_permission?('inbox_manage')).to be true
    end

    it 'agent with inbox_manage has permission' do
      expect(inbox_manager_au.has_permission?('inbox_manage')).to be true
    end

    it 'default agent lacks inbox_manage' do
      expect(agent_au.has_permission?('inbox_manage')).to be false
    end

    it 'agent with different role lacks inbox_manage' do
      expect(other_au.has_permission?('inbox_manage')).to be false
    end
  end
end
