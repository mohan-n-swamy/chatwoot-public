# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::Sla::EvaluateAppliedSlasJob, type: :job do
  it 'delegates to EvaluateAppliedSlasService' do
    service = instance_double(Overlay::Sla::EvaluateAppliedSlasService, perform: true)
    allow(Overlay::Sla::EvaluateAppliedSlasService).to receive(:new).and_return(service)

    described_class.perform_now

    expect(service).to have_received(:perform)
  end

  it 'is enqueued on the low queue' do
    expect(described_class.new.queue_name).to eq('low')
  end
end
