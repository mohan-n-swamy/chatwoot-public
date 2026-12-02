# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::BusinessHoursConfig, type: :model do
  let(:account) { create(:account) }
  let(:valid_schedule) do
    {
      '0' => nil,
      '1' => { 'open' => '09:00', 'close' => '18:00' },
      '2' => { 'open' => '09:00', 'close' => '18:00' },
      '3' => { 'open' => '09:00', 'close' => '18:00' },
      '4' => { 'open' => '09:00', 'close' => '18:00' },
      '5' => { 'open' => '09:00', 'close' => '18:00' },
      '6' => nil
    }
  end

  let(:config) do
    described_class.new(
      name: 'Standard IST',
      timezone: 'Asia/Kolkata',
      schedule: valid_schedule,
      holidays: [],
      account: account
    )
  end

  # Test 1: Valid schedule saves
  it 'saves with valid attributes' do
    expect(config).to be_valid
  end

  # Test 2: Invalid timezone rejects
  it 'rejects invalid timezone' do
    config.timezone = 'Not/A/Timezone'
    expect(config).not_to be_valid
    expect(config.errors[:timezone]).to be_present
  end

  it 'rejects invalid schedule format' do
    config.schedule = { 'monday' => { 'open' => '09:00' } }
    expect(config).not_to be_valid
    expect(config.errors[:schedule]).to be_present
  end

  # Test 3: open_on? returns false for holidays
  describe '#open_on?' do
    it 'returns false for holidays' do
      config.holidays = [Date.new(2026, 4, 14)]
      expect(config.open_on?(Date.new(2026, 4, 14))).to be false
    end

    # Test 4: open_on? returns false for days with null in schedule
    it 'returns false for closed days' do
      sunday = Date.new(2026, 4, 12) # Sunday
      expect(config.open_on?(sunday)).to be false
    end

    it 'returns true for open days' do
      monday = Date.new(2026, 4, 13) # Monday
      expect(config.open_on?(monday)).to be true
    end
  end

  # Test 5: open_at? respects timezone correctly
  describe '#open_at?' do
    let(:tz) { ActiveSupport::TimeZone['Asia/Kolkata'] }

    it 'returns true during business hours' do
      time = tz.parse('2026-04-13 10:00') # Monday 10:00 IST
      expect(config.open_at?(time)).to be true
    end

    it 'returns false outside business hours' do
      time = tz.parse('2026-04-13 20:00') # Monday 20:00 IST
      expect(config.open_at?(time)).to be false
    end

    it 'returns false on closed days' do
      time = tz.parse('2026-04-12 10:00') # Sunday 10:00 IST
      expect(config.open_at?(time)).to be false
    end

    it 'returns true at exactly open time' do
      time = tz.parse('2026-04-13 09:00')
      expect(config.open_at?(time)).to be true
    end

    it 'returns true at exactly close time' do
      time = tz.parse('2026-04-13 18:00')
      expect(config.open_at?(time)).to be true
    end
  end

  describe 'uniqueness' do
    it 'enforces name uniqueness per account' do
      config.save!
      dup = described_class.new(
        name: 'Standard IST',
        timezone: 'Asia/Kolkata',
        schedule: valid_schedule,
        account: account
      )
      expect(dup).not_to be_valid
    end
  end
end
