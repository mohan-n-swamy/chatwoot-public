# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::Sla::NextResponseTrigger do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:sla_policy) do
    Overlay::SlaPolicy.create!(
      name: 'Test SLA',
      first_response_time_threshold: 3600,
      next_response_time_threshold: 1800,
      account: account
    )
  end

  let!(:applied_sla) do
    Overlay::AppliedSla.create!(
      conversation: conversation,
      sla_policy: sla_policy,
      account: account,
      sla_status: :active,
      frt_due_at: 1.hour.from_now
    )
  end

  # Test 1: Incoming message sets nrt_due_at based on threshold
  it 'sets nrt_due_at on incoming message' do
    message = double('Message', incoming?: true, conversation: conversation)

    freeze_time do
      described_class.new(message).perform
      applied_sla.reload

      expect(applied_sla.nrt_due_at).to eq(Time.current + 1800)
      expect(applied_sla.nrt_met_at).to be_nil
    end
  end

  # Test 2: NRT not set if policy has no next_response_time_threshold
  it 'does nothing when policy has no NRT threshold' do
    sla_policy.update!(next_response_time_threshold: nil)
    message = double('Message', incoming?: true, conversation: conversation)

    described_class.new(message).perform
    applied_sla.reload

    expect(applied_sla.nrt_due_at).to be_nil
  end

  # Test 3: NRT not set if SLA is paused
  it 'does nothing when SLA is paused' do
    applied_sla.update!(paused_at: Time.current)
    message = double('Message', incoming?: true, conversation: conversation)

    described_class.new(message).perform
    applied_sla.reload

    expect(applied_sla.nrt_due_at).to be_nil
  end

  it 'ignores outgoing messages' do
    message = double('Message', incoming?: false, conversation: conversation)

    described_class.new(message).perform
    applied_sla.reload

    expect(applied_sla.nrt_due_at).to be_nil
  end
end
