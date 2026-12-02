# frozen_string_literal: true

require 'rails_helper'

# Detach-proof spec for the overlay SLA engine wiring (ADR-003).
# The SLA feature is only live if Overlay::SlaListener is registered in
# AsyncDispatcher#listeners. The unit specs in spec/overlay/listeners call the
# listener directly and so pass even when the listener is NOT wired into the
# dispatcher — which is exactly how the feature shipped inert. These examples go
# through the real dispatcher listener list so they fail if the registration in
# app/dispatchers/async_dispatcher.rb is removed or the SLA work stops attaching.
RSpec.describe 'SLA dispatch integration', type: :model do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  describe 'listener registration (detach guard)' do
    it 'registers Overlay::SlaListener in the AsyncDispatcher listeners' do
      expect(AsyncDispatcher.new.listeners).to include(Overlay::SlaListener.instance)
    end
  end

  describe 'conversation_created → AppliedSla attached' do
    let!(:sla_policy) do
      Overlay::SlaPolicy.create!(
        name: 'Default SLA',
        account: account,
        active: true,
        first_response_time_threshold: 3600,
        resolution_time_threshold: 86_400
      )
    end

    it 'attaches an AppliedSla when the dispatcher routes conversation_created to the SLA listener' do
      event = Events::Base.new('conversation.created', Time.current, conversation: conversation)
      sla_listener = AsyncDispatcher.new.listeners.find { |l| l.is_a?(Overlay::SlaListener) }
      expect(sla_listener).to be_present, 'Overlay::SlaListener not registered in AsyncDispatcher'

      expect do
        sla_listener.conversation_created(event)
      end.to change { Overlay::AppliedSla.where(conversation: conversation).count }.from(0).to(1)
    end
  end
end
