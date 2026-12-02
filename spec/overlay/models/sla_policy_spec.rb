# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::SlaPolicy, type: :model do
  let(:account) { create(:account) }

  let(:valid_attrs) do
    {
      name: 'Standard SLA',
      first_response_time_threshold: 3600,
      account: account
    }
  end

  describe 'validations' do
    # Test 1: Valid policy with FRT threshold saves
    it 'saves a valid policy with FRT threshold' do
      policy = described_class.new(valid_attrs)
      expect(policy).to be_valid
    end

    # Test 2: Policy without any threshold rejects
    it 'rejects a policy with no thresholds' do
      policy = described_class.new(name: 'Empty', account: account)
      expect(policy).not_to be_valid
      expect(policy.errors[:base]).to include('At least one SLA threshold must be set')
    end

    # Test 3: Policy name unique per account
    it 'enforces name uniqueness per account' do
      described_class.create!(valid_attrs)
      dup = described_class.new(valid_attrs)
      expect(dup).not_to be_valid
      expect(dup.errors[:name]).to include('has already been taken')
    end

    it 'allows same name in different accounts' do
      described_class.create!(valid_attrs)
      other_account = create(:account)
      other = described_class.new(valid_attrs.merge(account: other_account))
      expect(other).to be_valid
    end

    it 'rejects negative thresholds' do
      policy = described_class.new(valid_attrs.merge(first_response_time_threshold: -1))
      expect(policy).not_to be_valid
    end
  end

  describe '.matching_policy_for' do
    let(:conversation) { double('Conversation', inbox_id: 1, team_id: 2, priority: 'high', label_list: %w[vip]) }

    # Test 4: matching_policy_for returns highest priority match
    it 'returns the highest-priority matching policy' do
      low = described_class.create!(valid_attrs.merge(name: 'Low', priority: 1))
      high = described_class.create!(valid_attrs.merge(name: 'High', priority: 10))

      result = described_class.where(account: account).matching_policy_for(conversation)
      expect(result).to eq(high)
    end

    # Test 5: Policy with inbox scope matches only that inbox
    it 'matches only conversations with the scoped inbox' do
      policy = described_class.create!(valid_attrs)
      policy.sla_policy_scopes.create!(scope_type: 'inbox', scope_value: '1')

      expect(policy.matches_conversation?(conversation)).to be true

      other_convo = double('Conversation', inbox_id: 99, team_id: nil, priority: nil, label_list: [])
      expect(policy.matches_conversation?(other_convo)).to be false
    end

    # Test 6: Policy with multiple scopes requires ALL to match (AND logic)
    it 'requires all scopes to match (AND logic)' do
      policy = described_class.create!(valid_attrs)
      policy.sla_policy_scopes.create!(scope_type: 'inbox', scope_value: '1')
      policy.sla_policy_scopes.create!(scope_type: 'priority', scope_value: 'high')

      expect(policy.matches_conversation?(conversation)).to be true

      partial = double('Conversation', inbox_id: 1, team_id: nil, priority: 'low', label_list: [])
      expect(policy.matches_conversation?(partial)).to be false
    end

    # Test 7: Policy without scopes matches all conversations
    it 'matches all conversations when no scopes defined' do
      policy = described_class.create!(valid_attrs)
      any_convo = double('Conversation', inbox_id: 42, team_id: nil, priority: nil, label_list: [])
      expect(policy.matches_conversation?(any_convo)).to be true
    end
  end
end
