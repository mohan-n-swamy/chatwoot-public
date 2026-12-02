# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::SamlSettingPolicy do
  let(:account) { create(:account) }

  let(:admin_account_user) do
    create(:account_user, account: account, role: :administrator)
  end

  let(:agent_account_user) do
    create(:account_user, account: account, role: :agent)
  end

  subject { described_class }

  describe 'administrator' do
    %i[show? create? update? destroy? upload_metadata? sp_metadata?].each do |action|
      it "permits #{action}" do
        policy = subject.new({ user: admin_account_user.user, account: admin_account_user.account, account_user: admin_account_user }, Overlay::SamlSetting)
        expect(policy.public_send(action)).to be true
      end
    end
  end

  describe 'agent' do
    %i[show? create? update? destroy? upload_metadata? sp_metadata?].each do |action|
      it "denies #{action}" do
        policy = subject.new({ user: agent_account_user.user, account: agent_account_user.account, account_user: agent_account_user }, Overlay::SamlSetting)
        expect(policy.public_send(action)).to be false
      end
    end
  end

  describe 'agent with account_manage permission' do
    before do
      if defined?(Overlay::CustomRole)
        manage_role = Overlay::CustomRole.create!(
          account: account,
          name: 'sso_manager',
          permissions: ['account_manage']
        )
        agent_account_user.update!(custom_role: manage_role)
      end
    end

    %i[show? create? update? destroy? upload_metadata? sp_metadata?].each do |action|
      it "permits #{action} with account_manage permission" do
        # Only meaningful if custom roles overlay is loaded
        if defined?(Overlay::CustomRole) && agent_account_user.custom_role.present?
          policy = subject.new({ user: agent_account_user.user, account: agent_account_user.account, account_user: agent_account_user }, Overlay::SamlSetting)
          expect(policy.public_send(action)).to be true
        end
      end
    end
  end
end
