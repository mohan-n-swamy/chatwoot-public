# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::CustomRole, type: :model do
  let(:account) { create(:account) }
  let(:other_account) { create(:account) }

  describe 'validations' do
    it 'saves a valid role with valid permissions' do
      role = described_class.new(
        name: 'test_role',
        account: account,
        permissions: %w[conversation_read contact_read]
      )
      expect(role).to be_valid
      expect(role.save).to be true
    end

    it 'rejects a role with invalid permissions' do
      role = described_class.new(
        name: 'bad_role',
        account: account,
        permissions: %w[conversation_read totally_fake_permission]
      )
      expect(role).not_to be_valid
      expect(role.errors[:permissions]).to be_present
      expect(role.errors[:permissions].first).to include('totally_fake_permission')
    end

    it 'enforces role name uniqueness per account' do
      described_class.create!(
        name: 'supervisor',
        account: account,
        permissions: %w[conversation_read]
      )
      duplicate = described_class.new(
        name: 'supervisor',
        account: account,
        permissions: %w[contact_read]
      )
      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:name]).to be_present
    end

    it 'allows the same role name in different accounts' do
      role_a = described_class.create!(
        name: 'supervisor',
        account: account,
        permissions: %w[conversation_read]
      )
      role_b = described_class.new(
        name: 'supervisor',
        account: other_account,
        permissions: %w[contact_read]
      )
      expect(role_b).to be_valid
      expect(role_b.save).to be true
      expect(role_a.reload).to be_persisted
    end

    it 'rejects a role with empty permissions' do
      role = described_class.new(
        name: 'empty_role',
        account: account,
        permissions: []
      )
      expect(role).not_to be_valid
      expect(role.errors[:permissions]).to be_present
    end

    it 'requires a name' do
      role = described_class.new(
        name: nil,
        account: account,
        permissions: %w[conversation_read]
      )
      expect(role).not_to be_valid
      expect(role.errors[:name]).to be_present
    end
  end

  describe 'associations' do
    it 'nullifies account_user custom_role_id on destroy' do
      role = described_class.create!(
        name: 'to_delete',
        account: account,
        permissions: %w[conversation_read]
      )
      user = create(:user)
      account_user = create(:account_user, account: account, user: user, role: :agent)
      account_user.update!(custom_role_id: role.id)

      role.destroy!
      expect(account_user.reload.custom_role_id).to be_nil
    end
  end

  describe 'constants' do
    it 'defines exactly 31 valid permissions' do
      expect(described_class::VALID_PERMISSIONS.length).to eq(31)
    end

    it 'defines default agent permissions as a subset of valid permissions' do
      expect(described_class::DEFAULT_AGENT_PERMISSIONS - described_class::VALID_PERMISSIONS).to be_empty
    end

    it 'defines seed roles with valid permissions' do
      described_class::SEED_ROLES.each do |name, perms|
        invalid = perms - described_class::VALID_PERMISSIONS
        expect(invalid).to be_empty, "Seed role '#{name}' has invalid permissions: #{invalid}"
      end
    end
  end
end
