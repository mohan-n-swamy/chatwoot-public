# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::ScheduledRule, type: :model do
  let(:account) { create(:account) }

  let(:valid_conditions) do
    [{ 'field' => 'status', 'operator' => 'equal_to', 'value' => 'open' }]
  end

  let(:valid_actions) do
    [{ 'action_type' => 'add_label', 'value' => 'stale' }]
  end

  let(:valid_attributes) do
    {
      name: 'Test Rule',
      conditions: valid_conditions,
      actions: valid_actions,
      check_interval_minutes: 15,
      account: account
    }
  end

  describe 'validations' do
    it 'saves with all required fields present' do
      rule = described_class.new(valid_attributes)
      expect(rule).to be_valid
    end

    it 'rejects empty conditions' do
      rule = described_class.new(valid_attributes.merge(conditions: []))
      expect(rule).not_to be_valid
      expect(rule.errors[:conditions]).to be_present
    end

    it 'rejects empty actions' do
      rule = described_class.new(valid_attributes.merge(actions: []))
      expect(rule).not_to be_valid
      expect(rule.errors[:actions]).to be_present
    end

    it 'rejects invalid field name in conditions' do
      bad_conditions = [{ 'field' => 'invalid_field', 'operator' => 'equal_to', 'value' => 'x' }]
      rule = described_class.new(valid_attributes.merge(conditions: bad_conditions))
      expect(rule).not_to be_valid
      expect(rule.errors[:conditions].join).to include('invalid field')
    end

    it 'rejects invalid operator' do
      bad_conditions = [{ 'field' => 'status', 'operator' => 'banana', 'value' => 'x' }]
      rule = described_class.new(valid_attributes.merge(conditions: bad_conditions))
      expect(rule).not_to be_valid
      expect(rule.errors[:conditions].join).to include('invalid operator')
    end

    it 'rejects invalid action_type' do
      bad_actions = [{ 'action_type' => 'launch_missiles' }]
      rule = described_class.new(valid_attributes.merge(actions: bad_actions))
      expect(rule).not_to be_valid
      expect(rule.errors[:actions].join).to include('invalid action_type')
    end

    it 'rejects check_interval_minutes below 5' do
      rule = described_class.new(valid_attributes.merge(check_interval_minutes: 4))
      expect(rule).not_to be_valid
      expect(rule.errors[:check_interval_minutes]).to be_present
    end

    it 'rejects check_interval_minutes above 1440' do
      rule = described_class.new(valid_attributes.merge(check_interval_minutes: 1441))
      expect(rule).not_to be_valid
      expect(rule.errors[:check_interval_minutes]).to be_present
    end

    it 'enforces name uniqueness per account' do
      described_class.create!(valid_attributes)
      duplicate = described_class.new(valid_attributes.merge(name: 'Test Rule'))
      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:name]).to be_present
    end

    it 'allows custom_attributes.* fields' do
      custom_conditions = [{ 'field' => 'custom_attributes.vip', 'operator' => 'equal_to', 'value' => 'true' }]
      rule = described_class.new(valid_attributes.merge(conditions: custom_conditions))
      expect(rule).to be_valid
    end
  end

  describe 'scopes' do
    it 'due_for_evaluation returns rules past their interval' do
      rule = described_class.create!(
        valid_attributes.merge(
          last_evaluated_at: 20.minutes.ago,
          check_interval_minutes: 15
        )
      )
      expect(described_class.due_for_evaluation).to include(rule)
    end

    it 'due_for_evaluation skips disabled rules' do
      rule = described_class.create!(
        valid_attributes.merge(
          enabled: false,
          last_evaluated_at: 20.minutes.ago,
          check_interval_minutes: 15
        )
      )
      expect(described_class.due_for_evaluation).not_to include(rule)
    end

    it 'due_for_evaluation includes never-evaluated rules' do
      rule = described_class.create!(
        valid_attributes.merge(last_evaluated_at: nil)
      )
      expect(described_class.due_for_evaluation).to include(rule)
    end
  end

  describe 'associations' do
    it 'belongs to account' do
      rule = described_class.new(valid_attributes)
      expect(rule.account).to eq(account)
    end

    it 'has many scheduled_rule_executions' do
      rule = described_class.create!(valid_attributes)
      execution = Overlay::ScheduledRuleExecution.create!(
        scheduled_rule: rule,
        account: account,
        started_at: Time.current
      )
      expect(rule.scheduled_rule_executions).to include(execution)
    end

    it 'destroys executions when rule is destroyed' do
      rule = described_class.create!(valid_attributes)
      Overlay::ScheduledRuleExecution.create!(
        scheduled_rule: rule,
        account: account,
        started_at: Time.current
      )
      expect { rule.destroy! }.to change(Overlay::ScheduledRuleExecution, :count).by(-1)
    end
  end
end
