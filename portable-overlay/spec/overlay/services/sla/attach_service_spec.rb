# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::Sla::AttachService do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  # Test 1: Attaches SLA on conversation create with correct due_at
  it 'attaches SLA with correct due_at times' do
    policy = Overlay::SlaPolicy.create!(
      name: 'Standard',
      first_response_time_threshold: 3600, # 1 hour
      resolution_time_threshold: 86_400,   # 24 hours
      account: account
    )

    freeze_time do
      described_class.new(conversation).perform

      applied = conversation.reload.overlay_applied_sla
      expect(applied).to be_present
      expect(applied.sla_policy).to eq(policy)
      expect(applied.frt_due_at).to eq(Time.current + 3600)
      expect(applied.rt_due_at).to eq(Time.current + 86_400)
      expect(applied.sla_status).to eq('active')
    end
  end

  # Test 2: No SLA attached if no matching policy
  it 'does nothing when no matching policy exists' do
    described_class.new(conversation).perform
    expect(conversation.reload.overlay_applied_sla).to be_nil
  end

  # Test 3: Highest priority policy wins when two match
  it 'attaches the highest-priority matching policy' do
    low = Overlay::SlaPolicy.create!(
      name: 'Low Priority',
      first_response_time_threshold: 7200,
      priority: 1,
      account: account
    )
    high = Overlay::SlaPolicy.create!(
      name: 'High Priority',
      first_response_time_threshold: 1800,
      priority: 10,
      account: account
    )

    described_class.new(conversation).perform

    applied = conversation.reload.overlay_applied_sla
    expect(applied.sla_policy).to eq(high)
  end

  # Test 4: Business hours config affects due_at calculation
  it 'uses business hours to calculate due_at when config present' do
    bh = Overlay::BusinessHoursConfig.create!(
      name: 'IST Hours',
      timezone: 'Asia/Kolkata',
      schedule: {
        '0' => nil,
        '1' => { 'open' => '09:00', 'close' => '18:00' },
        '2' => { 'open' => '09:00', 'close' => '18:00' },
        '3' => { 'open' => '09:00', 'close' => '18:00' },
        '4' => { 'open' => '09:00', 'close' => '18:00' },
        '5' => { 'open' => '09:00', 'close' => '18:00' },
        '6' => nil
      },
      holidays: [],
      account: account
    )

    policy = Overlay::SlaPolicy.create!(
      name: 'BH SLA',
      first_response_time_threshold: 3600,
      business_hours_config: bh,
      account: account
    )

    tz = ActiveSupport::TimeZone['Asia/Kolkata']
    # Friday at 17:30 IST -- 30 min left in day
    travel_to tz.parse('2026-04-17 17:30') do
      described_class.new(conversation).perform
      applied = conversation.reload.overlay_applied_sla

      # 30 min Friday + 30 min Monday morning = Monday 09:30
      expected = tz.parse('2026-04-20 09:30')
      expect(applied.frt_due_at).to eq(expected)
    end
  end

  # Test 5: No business hours config = 24/7 (simple addition)
  it 'uses simple addition when no business hours config' do
    policy = Overlay::SlaPolicy.create!(
      name: 'Simple',
      first_response_time_threshold: 3600,
      account: account
    )

    freeze_time do
      described_class.new(conversation).perform
      applied = conversation.reload.overlay_applied_sla
      expect(applied.frt_due_at).to eq(Time.current + 3600)
    end
  end
end
