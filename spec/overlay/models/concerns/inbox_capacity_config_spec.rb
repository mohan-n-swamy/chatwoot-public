# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::InboxCapacityConfig, type: :model do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }

  describe '#assignment_strategy' do
    context 'when auto_assignment_config has assignment_strategy set' do
      before { inbox.update!(auto_assignment_config: { 'assignment_strategy' => 'capacity_aware' }) }

      it 'returns the configured strategy' do
        expect(inbox.assignment_strategy).to eq('capacity_aware')
      end
    end

    context 'when auto_assignment_config is nil' do
      before { inbox.update!(auto_assignment_config: nil) }

      it 'defaults to round_robin' do
        expect(inbox.assignment_strategy).to eq('round_robin')
      end
    end

    context 'when auto_assignment_config exists but has no assignment_strategy key' do
      before { inbox.update!(auto_assignment_config: { 'some_other_key' => true }) }

      it 'defaults to round_robin' do
        expect(inbox.assignment_strategy).to eq('round_robin')
      end
    end

    context 'when strategy is explicitly round_robin' do
      before { inbox.update!(auto_assignment_config: { 'assignment_strategy' => 'round_robin' }) }

      it 'returns round_robin' do
        expect(inbox.assignment_strategy).to eq('round_robin')
      end
    end
  end

  describe '#capacity_aware_assignment?' do
    it 'returns true when strategy is capacity_aware' do
      inbox.update!(auto_assignment_config: { 'assignment_strategy' => 'capacity_aware' })
      expect(inbox.capacity_aware_assignment?).to be true
    end

    it 'returns false when strategy is round_robin' do
      inbox.update!(auto_assignment_config: { 'assignment_strategy' => 'round_robin' })
      expect(inbox.capacity_aware_assignment?).to be false
    end

    it 'returns false when no config is set' do
      inbox.update!(auto_assignment_config: nil)
      expect(inbox.capacity_aware_assignment?).to be false
    end
  end
end
