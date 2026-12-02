# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::AppliedSla, type: :model do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:sla_policy) do
    Overlay::SlaPolicy.create!(
      name: 'Test SLA',
      first_response_time_threshold: 3600,
      resolution_time_threshold: 86_400,
      account: account
    )
  end

  let(:applied_sla) do
    described_class.create!(
      conversation: conversation,
      sla_policy: sla_policy,
      account: account,
      sla_status: :active,
      frt_due_at: 1.hour.from_now,
      rt_due_at: 24.hours.from_now
    )
  end

  # Test 1: One applied SLA per conversation (uniqueness)
  describe 'uniqueness' do
    it 'enforces one applied SLA per conversation' do
      applied_sla # create the first one
      dup = described_class.new(
        conversation: conversation,
        sla_policy: sla_policy,
        account: account,
        sla_status: :active
      )
      expect(dup).not_to be_valid
      expect(dup.errors[:conversation_id]).to include('has already been taken')
    end
  end

  # Test 2: frt_breached? returns true when past due
  describe '#frt_breached?' do
    it 'returns true when past due and not met' do
      applied_sla.update!(frt_due_at: 1.hour.ago)
      expect(applied_sla.frt_breached?).to be true
    end

    it 'returns false when already met' do
      applied_sla.update!(frt_met_at: Time.current)
      expect(applied_sla.frt_breached?).to be false
    end

    it 'returns false when not yet due' do
      expect(applied_sla.frt_breached?).to be false
    end
  end

  # Test 3: paused? returns true when paused_at set
  describe '#paused?' do
    it 'returns true when paused_at is set' do
      applied_sla.update!(paused_at: Time.current)
      expect(applied_sla.paused?).to be true
    end

    it 'returns false when paused_at is nil' do
      expect(applied_sla.paused?).to be false
    end
  end

  # Test 4: time_remaining_for returns correct seconds
  describe '#time_remaining_for' do
    it 'returns seconds remaining until due' do
      applied_sla.update!(frt_due_at: 30.minutes.from_now)
      remaining = applied_sla.time_remaining_for(:frt)
      expect(remaining).to be_within(5).of(1800) # ~30 minutes
    end

    # Test 5: time_remaining_for returns 0 when already met
    it 'returns 0 when already met' do
      applied_sla.update!(frt_met_at: Time.current)
      expect(applied_sla.time_remaining_for(:frt)).to eq(0)
    end

    it 'returns nil when threshold not tracked' do
      applied_sla.update!(nrt_due_at: nil)
      expect(applied_sla.time_remaining_for(:nrt)).to be_nil
    end
  end

  describe 'scopes' do
    it 'breachable returns active, non-paused SLAs' do
      paused = described_class.create!(
        conversation: create(:conversation, account: account),
        sla_policy: sla_policy,
        account: account,
        sla_status: :active,
        paused_at: Time.current
      )

      expect(described_class.breachable).to include(applied_sla)
      expect(described_class.breachable).not_to include(paused)
    end
  end
end
