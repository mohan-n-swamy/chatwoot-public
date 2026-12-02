# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::RolePermissions, type: :model do
  let(:account) { create(:account) }

  let(:admin_user) { create(:user) }
  let(:admin_au) do
    create(:account_user, account: account, user: admin_user, role: :administrator)
  end

  let(:agent_user) { create(:user) }
  let(:agent_au) do
    create(:account_user, account: account, user: agent_user, role: :agent)
  end

  let(:billing_role) do
    Overlay::CustomRole.create!(
      name: 'billing_only',
      account: account,
      permissions: %w[conversation_read contact_read report_read billing_manage]
    )
  end

  let(:agent_with_billing) do
    user = create(:user)
    au = create(:account_user, account: account, user: user, role: :agent)
    au.update!(custom_role_id: billing_role.id)
    au
  end

  describe '#has_permission?' do
    it 'returns true for ANY permission when user is administrator' do
      expect(admin_au.has_permission?('conversation_read')).to be true
      expect(admin_au.has_permission?('account_manage')).to be true
      expect(admin_au.has_permission?('totally_made_up')).to be true
    end

    it 'returns true for default agent permissions when agent has no custom role' do
      expect(agent_au.has_permission?('conversation_read')).to be true
      expect(agent_au.has_permission?('conversation_write')).to be true
      expect(agent_au.has_permission?('contact_read')).to be true
      expect(agent_au.has_permission?('contact_write')).to be true
      expect(agent_au.has_permission?('canned_response_read')).to be true
      expect(agent_au.has_permission?('macro_read')).to be true
      expect(agent_au.has_permission?('knowledge_base_read')).to be true
    end

    it 'returns false for admin permissions when agent has no custom role' do
      expect(agent_au.has_permission?('account_manage')).to be false
      expect(agent_au.has_permission?('billing_manage')).to be false
      expect(agent_au.has_permission?('role_manage')).to be false
      expect(agent_au.has_permission?('audit_log_read')).to be false
      expect(agent_au.has_permission?('inbox_manage')).to be false
    end

    it 'returns true for permissions granted by custom role' do
      expect(agent_with_billing.has_permission?('billing_manage')).to be true
      expect(agent_with_billing.has_permission?('report_read')).to be true
      expect(agent_with_billing.has_permission?('conversation_read')).to be true
    end

    it 'returns false for permissions NOT in custom role (even if in default agent set)' do
      # billing_only role does NOT include conversation_write, which IS a default agent perm
      expect(agent_with_billing.has_permission?('conversation_write')).to be false
      expect(agent_with_billing.has_permission?('contact_write')).to be false
    end
  end

  describe '#has_any_permission?' do
    it 'returns true if any of the given permissions match' do
      expect(agent_au.has_any_permission?('account_manage', 'conversation_read')).to be true
    end

    it 'returns false if none of the given permissions match' do
      expect(agent_au.has_any_permission?('account_manage', 'billing_manage')).to be false
    end

    it 'works with array argument' do
      expect(agent_au.has_any_permission?(%w[account_manage conversation_read])).to be true
    end
  end
end
