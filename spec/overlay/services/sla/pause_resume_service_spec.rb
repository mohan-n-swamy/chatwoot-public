# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::Sla::PauseResumeService do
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

  let!(:applied_sla) do
    Overlay::AppliedSla.create!(
      conversation: conversation,
      sla_policy: sla_policy,
      account: account,
      sla_status: :active,
      frt_due_at: 1.hour.from_now,
      rt_due_at: 24.hours.from_now
    )
  end

  let(:service) { described_class.new(conversation) }

  # Test 1: Pause sets paused_at timestamp
  describe '#pause!' do
    it 'sets paused_at timestamp' do
      freeze_time do
        service.pause!
        applied_sla.reload
        expect(applied_sla.paused_at).to eq(Time.current)
      end
    end

    it 'creates a paused event' do
      expect { service.pause! }
        .to change { applied_sla.sla_events.where(event_type: :paused).count }.by(1)
    end

    # Test 4: Pause on already-paused is no-op
    it 'is a no-op when already paused' do
      applied_sla.update!(paused_at: 1.hour.ago)
      expect { service.pause! }
        .not_to(change { applied_sla.sla_events.count })
    end
  end

  describe '#resume!' do
    before do
      applied_sla.update!(paused_at: 1.hour.ago)
    end

    # Test 2: Resume clears paused_at and shifts all pending deadlines forward
    it 'clears paused_at and shifts deadlines forward' do
      original_frt = applied_sla.frt_due_at
      original_rt = applied_sla.rt_due_at

      service.resume!
      applied_sla.reload

      expect(applied_sla.paused_at).to be_nil
      # Shifted by ~3600 seconds (1 hour pause)
      expect(applied_sla.frt_due_at).to be_within(5.seconds).of(original_frt + 3600)
      expect(applied_sla.rt_due_at).to be_within(5.seconds).of(original_rt + 3600)
    end

    it 'creates a resumed event' do
      expect { service.resume! }
        .to change { applied_sla.sla_events.where(event_type: :resumed).count }.by(1)
    end

    # Test 3: Resume accumulates paused_duration_seconds across multiple cycles
    it 'accumulates paused_duration across multiple pause/resume cycles' do
      # First cycle: paused 1 hour ago -> ~3600s
      service.resume!
      applied_sla.reload
      first_total = applied_sla.paused_duration_seconds

      # Second cycle -- reload conversation to clear cached association
      applied_sla.update!(paused_at: 30.minutes.ago)
      conversation.reload
      described_class.new(conversation).resume!
      applied_sla.reload

      expect(applied_sla.paused_duration_seconds).to be > first_total
      # Total should be ~5400 (3600 + 1800)
      expect(applied_sla.paused_duration_seconds).to be_within(10).of(5400)
    end

    # Test 5: Resume on non-paused is no-op
    it 'is a no-op when not paused' do
      applied_sla.update!(paused_at: nil)
      expect { service.resume! }
        .not_to(change { applied_sla.sla_events.count })
    end

    # Test 6: Only pending (unmet) deadlines shift on resume
    it 'does not shift already-met deadlines' do
      applied_sla.update!(frt_met_at: 2.hours.ago) # FRT already met
      original_frt = applied_sla.frt_due_at
      original_rt = applied_sla.rt_due_at

      service.resume!
      applied_sla.reload

      # FRT should NOT be shifted (already met)
      expect(applied_sla.frt_due_at).to eq(original_frt)
      # RT should be shifted (still pending)
      expect(applied_sla.rt_due_at).not_to eq(original_rt)
    end
  end
end
