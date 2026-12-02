# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::Sla::EvaluateAppliedSlasService do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:sla_policy) do
    Overlay::SlaPolicy.create!(
      name: 'Test SLA',
      first_response_time_threshold: 3600,
      next_response_time_threshold: 1800,
      resolution_time_threshold: 86_400,
      account: account
    )
  end

  let(:service) { described_class.new }

  # Test 1: FRT breach: past frt_due_at -> creates SlaEvent(frt_breached)
  it 'creates frt_breached event when FRT is past due' do
    applied_sla = Overlay::AppliedSla.create!(
      conversation: conversation,
      sla_policy: sla_policy,
      account: account,
      sla_status: :active,
      frt_due_at: 1.hour.ago
    )

    expect { service.perform }
      .to change { applied_sla.sla_events.where(event_type: :frt_breached).count }.by(1)
  end

  # Test 2: Breach idempotency: run twice -> only one SlaEvent
  it 'is idempotent -- running twice creates only one breach event' do
    applied_sla = Overlay::AppliedSla.create!(
      conversation: conversation,
      sla_policy: sla_policy,
      account: account,
      sla_status: :active,
      frt_due_at: 1.hour.ago
    )

    service.perform
    service.perform

    expect(applied_sla.sla_events.where(event_type: :frt_breached).count).to eq(1)
  end

  # Test 3: Paused SLAs are skipped (no breach event)
  it 'skips paused SLAs' do
    applied_sla = Overlay::AppliedSla.create!(
      conversation: conversation,
      sla_policy: sla_policy,
      account: account,
      sla_status: :active,
      frt_due_at: 1.hour.ago,
      paused_at: 2.hours.ago
    )

    service.perform

    expect(applied_sla.sla_events.where(event_type: :frt_breached).count).to eq(0)
  end

  # Test 4: RT breach marks sla_status as :missed
  it 'marks sla_status as missed on RT breach' do
    applied_sla = Overlay::AppliedSla.create!(
      conversation: conversation,
      sla_policy: sla_policy,
      account: account,
      sla_status: :active,
      rt_due_at: 1.hour.ago
    )

    service.perform

    applied_sla.reload
    expect(applied_sla.sla_status).to eq('missed')
    expect(applied_sla.sla_events.where(event_type: :rt_breached).count).to eq(1)
  end

  # Test 5: NRT breach detection works
  it 'creates nrt_breached event when NRT is past due' do
    applied_sla = Overlay::AppliedSla.create!(
      conversation: conversation,
      sla_policy: sla_policy,
      account: account,
      sla_status: :active,
      nrt_due_at: 30.minutes.ago
    )

    expect { service.perform }
      .to change { applied_sla.sla_events.where(event_type: :nrt_breached).count }.by(1)
  end

  # Test 6: Webhook fires on breach for webhooks subscribed to the SLA event (M-001).
  it 'dispatches webhook on breach to subscribed webhooks' do
    webhook = create(:webhook, account: account, inbox_id: nil, subscriptions: %w[sla.frt_breached])
    applied_sla = Overlay::AppliedSla.create!(
      conversation: conversation,
      sla_policy: sla_policy,
      account: account,
      sla_status: :active,
      frt_due_at: 1.hour.ago
    )

    allow(WebhookJob).to receive(:perform_later)

    service.perform

    expect(WebhookJob).to have_received(:perform_later).with(
      webhook.url,
      hash_including(:event, :applied_sla_id, :conversation_id, :sla_policy_name, :event_type, :breached_at),
      :account_webhook,
      secret: webhook.secret
    )
  end

  # M-001 G-guard: a webhook NOT subscribed to the SLA event must not be spammed.
  it 'does not dispatch to webhooks not subscribed to the SLA event' do
    create(:webhook, account: account, inbox_id: nil, subscriptions: %w[message_created])
    Overlay::AppliedSla.create!(
      conversation: conversation,
      sla_policy: sla_policy,
      account: account,
      sla_status: :active,
      frt_due_at: 1.hour.ago
    )

    allow(WebhookJob).to receive(:perform_later)

    service.perform

    expect(WebhookJob).not_to have_received(:perform_later)
  end
end
