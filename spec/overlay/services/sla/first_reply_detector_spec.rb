# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::Sla::FirstReplyDetector do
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

  # Test 1: Outgoing message marks frt_met_at
  it 'marks frt_met_at on first outgoing message' do
    message = double(
      'Message',
      outgoing?: true,
      message_type: 'outgoing',
      conversation: conversation,
      created_at: Time.current
    )

    described_class.new(message).perform
    applied_sla.reload

    expect(applied_sla.frt_met_at).to be_present
    expect(applied_sla.sla_events.where(event_type: :frt_met).count).to eq(1)
  end

  # Test 2: System message does NOT trigger FRT
  it 'ignores system messages' do
    message = double(
      'Message',
      outgoing?: true,
      message_type: 'activity',
      conversation: conversation,
      created_at: Time.current
    )

    described_class.new(message).perform
    applied_sla.reload

    expect(applied_sla.frt_met_at).to be_nil
  end

  # Test 3: Second outgoing message does NOT re-trigger FRT
  it 'does not re-trigger FRT on second outgoing message' do
    first_time = 30.minutes.ago
    applied_sla.update!(frt_met_at: first_time)
    # Re-read from DB to get database-truncated precision
    db_first_time = applied_sla.reload.frt_met_at

    message = double(
      'Message',
      outgoing?: true,
      message_type: 'outgoing',
      conversation: conversation,
      created_at: Time.current
    )

    described_class.new(message).perform
    applied_sla.reload

    expect(applied_sla.frt_met_at).to eq(db_first_time) # unchanged
  end

  # Test 4: NRT is cleared on outgoing message
  it 'clears nrt_due_at on outgoing message' do
    applied_sla.update!(nrt_due_at: 30.minutes.from_now, frt_met_at: 1.hour.ago)

    message = double(
      'Message',
      outgoing?: true,
      message_type: 'outgoing',
      conversation: conversation,
      created_at: Time.current
    )

    described_class.new(message).perform
    applied_sla.reload

    expect(applied_sla.nrt_due_at).to be_nil
    expect(applied_sla.nrt_met_at).to be_present
  end
end
