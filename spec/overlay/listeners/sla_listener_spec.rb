# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::SlaListener do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:listener) { described_class.instance }

  # Test 1: conversation_created triggers AttachService
  describe '#conversation_created' do
    it 'triggers AttachService' do
      event = double('Event', data: { conversation: conversation })
      service = instance_double(Overlay::Sla::AttachService, perform: true)
      allow(Overlay::Sla::AttachService).to receive(:new).with(conversation).and_return(service)

      listener.conversation_created(event)

      expect(service).to have_received(:perform)
    end
  end

  describe '#conversation_status_changed' do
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

    # Test 2: conversation snoozed triggers pause
    it 'pauses SLA when snoozed' do
      allow(conversation).to receive(:status).and_return('snoozed')
      event = double('Event', data: { conversation: conversation })

      listener.conversation_status_changed(event)
      applied_sla.reload

      expect(applied_sla.paused_at).to be_present
    end

    # Test 3: conversation set to pending triggers pause
    it 'pauses SLA when set to pending' do
      allow(conversation).to receive(:status).and_return('pending')
      event = double('Event', data: { conversation: conversation })

      listener.conversation_status_changed(event)
      applied_sla.reload

      expect(applied_sla.paused_at).to be_present
    end

    # Test 4: conversation reopened triggers resume
    it 'resumes SLA when reopened' do
      applied_sla.update!(paused_at: 1.hour.ago)
      allow(conversation).to receive(:status).and_return('open')
      event = double('Event', data: { conversation: conversation })

      listener.conversation_status_changed(event)
      applied_sla.reload

      expect(applied_sla.paused_at).to be_nil
    end

    # Test 5: conversation resolved records resolution + sets hit/missed
    it 'records resolution and sets status to hit when in time' do
      allow(conversation).to receive(:status).and_return('resolved')
      event = double('Event', data: { conversation: conversation })

      listener.conversation_status_changed(event)
      applied_sla.reload

      expect(applied_sla.rt_met_at).to be_present
      expect(applied_sla.sla_status).to eq('hit')
    end

    it 'records resolution and sets status to missed when late' do
      applied_sla.update!(rt_due_at: 1.hour.ago)
      allow(conversation).to receive(:status).and_return('resolved')
      event = double('Event', data: { conversation: conversation })

      listener.conversation_status_changed(event)
      applied_sla.reload

      expect(applied_sla.sla_status).to eq('missed')
    end
  end

  describe '#message_created' do
    # Test 6: message_created (outgoing) triggers FirstReplyDetector
    it 'triggers FirstReplyDetector for outgoing messages' do
      message = double('Message', conversation: conversation)
      event = double('Event', data: { message: message })

      frd = instance_double(Overlay::Sla::FirstReplyDetector, perform: true)
      nrt = instance_double(Overlay::Sla::NextResponseTrigger, perform: true)
      allow(Overlay::Sla::FirstReplyDetector).to receive(:new).with(message).and_return(frd)
      allow(Overlay::Sla::NextResponseTrigger).to receive(:new).with(message).and_return(nrt)

      listener.message_created(event)

      expect(frd).to have_received(:perform)
      expect(nrt).to have_received(:perform)
    end

    # Test 7: message_created (incoming) triggers NextResponseTrigger
    it 'triggers NextResponseTrigger for incoming messages' do
      message = double('Message', conversation: conversation)
      event = double('Event', data: { message: message })

      frd = instance_double(Overlay::Sla::FirstReplyDetector, perform: true)
      nrt = instance_double(Overlay::Sla::NextResponseTrigger, perform: true)
      allow(Overlay::Sla::FirstReplyDetector).to receive(:new).with(message).and_return(frd)
      allow(Overlay::Sla::NextResponseTrigger).to receive(:new).with(message).and_return(nrt)

      listener.message_created(event)

      expect(nrt).to have_received(:perform)
    end
  end
end
