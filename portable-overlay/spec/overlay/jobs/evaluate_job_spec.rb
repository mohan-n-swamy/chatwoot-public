# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::ScheduledRules::EvaluateJob, type: :job do
  describe '#perform' do
    it 'delegates to EvaluateService' do
      service_instance = instance_double(Overlay::ScheduledRules::EvaluateService)
      allow(Overlay::ScheduledRules::EvaluateService).to receive(:new).and_return(service_instance)
      expect(service_instance).to receive(:perform)

      described_class.perform_now
    end

    it 'is enqueued to the low queue' do
      expect(described_class.new.queue_name).to eq('low')
    end
  end
end
