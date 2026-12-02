# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::Sla::BusinessTimeCalculator do
  # Standard config: Mon-Fri 09:00-18:00, Asia/Kolkata
  let(:account) { create(:account) }
  let(:standard_schedule) do
    {
      '0' => nil, # Sunday closed
      '1' => { 'open' => '09:00', 'close' => '18:00' },
      '2' => { 'open' => '09:00', 'close' => '18:00' },
      '3' => { 'open' => '09:00', 'close' => '18:00' },
      '4' => { 'open' => '09:00', 'close' => '18:00' },
      '5' => { 'open' => '09:00', 'close' => '18:00' },
      '6' => nil  # Saturday closed
    }
  end

  let(:bh_config) do
    Overlay::BusinessHoursConfig.new(
      name: 'Standard IST',
      timezone: 'Asia/Kolkata',
      schedule: standard_schedule,
      holidays: [],
      account: account
    )
  end

  let(:calculator) { described_class.new(bh_config) }
  let(:tz) { ActiveSupport::TimeZone['Asia/Kolkata'] }

  describe '#add_business_seconds' do
    # Test 1: Friday 5pm + 2h business = 1h today (17-18) + 1h Monday (09-10)
    it 'spans weekends: Friday 17:00 + 2h = Monday 10:00' do
      # Friday at 17:00 IST
      start = tz.parse('2026-04-17 17:00') # Friday
      result = calculator.add_business_seconds(start, 7200) # 2 hours

      expected = tz.parse('2026-04-20 10:00') # Monday 10:00
      expect(result).to eq(expected)
    end

    # Test 2: DST spring-forward (US/Eastern)
    it 'handles DST spring-forward correctly' do
      us_schedule = {
        '0' => nil,
        '1' => { 'open' => '09:00', 'close' => '18:00' },
        '2' => { 'open' => '09:00', 'close' => '18:00' },
        '3' => { 'open' => '09:00', 'close' => '18:00' },
        '4' => { 'open' => '09:00', 'close' => '18:00' },
        '5' => { 'open' => '09:00', 'close' => '18:00' },
        '6' => nil
      }
      us_config = Overlay::BusinessHoursConfig.new(
        name: 'US Eastern',
        timezone: 'America/New_York',
        schedule: us_schedule,
        holidays: [],
        account: account
      )
      us_calc = described_class.new(us_config)
      us_tz = ActiveSupport::TimeZone['America/New_York']

      # Spring forward 2026: March 8. Start Friday March 6 at 17:00 EST.
      # 1h left Friday (17:00-18:00). 3600 - 3600 = 0 remaining. Result = Friday 18:00.
      start = us_tz.parse('2026-03-06 17:00')
      result = us_calc.add_business_seconds(start, 3600) # 1 hour

      expected = us_tz.parse('2026-03-06 18:00') # Consumed entirely on Friday
      expect(result).to eq(expected)
    end

    # Test 3: DST fall-back (US/Eastern)
    it 'handles DST fall-back without double-counting' do
      us_schedule = {
        '0' => nil,
        '1' => { 'open' => '09:00', 'close' => '18:00' },
        '2' => { 'open' => '09:00', 'close' => '18:00' },
        '3' => { 'open' => '09:00', 'close' => '18:00' },
        '4' => { 'open' => '09:00', 'close' => '18:00' },
        '5' => { 'open' => '09:00', 'close' => '18:00' },
        '6' => nil
      }
      us_config = Overlay::BusinessHoursConfig.new(
        name: 'US Eastern FB',
        timezone: 'America/New_York',
        schedule: us_schedule,
        holidays: [],
        account: account
      )
      us_calc = described_class.new(us_config)
      us_tz = ActiveSupport::TimeZone['America/New_York']

      # Fall back 2026: November 1. Start Friday Oct 30 at 17:00 EDT.
      # 1h left Friday (17:00-18:00). 3600 - 3600 = 0 remaining. Result = Friday 18:00.
      start = us_tz.parse('2026-10-30 17:00')
      result = us_calc.add_business_seconds(start, 3600)

      expected = us_tz.parse('2026-10-30 18:00') # Consumed entirely on Friday
      expect(result).to eq(expected)
    end

    # Test 4: Public holiday mid-week
    # Tue 17:00 + 2h = 1h today (17-18) + skip Wed holiday + 1h Thu (09-10)
    it 'skips holidays: Tue 17:00 + 2h with Wed holiday = Thu 10:00' do
      holiday_config = Overlay::BusinessHoursConfig.new(
        name: 'With Holiday',
        timezone: 'Asia/Kolkata',
        schedule: standard_schedule,
        holidays: [Date.new(2026, 4, 15)], # Wednesday
        account: account
      )
      calc = described_class.new(holiday_config)

      start = tz.parse('2026-04-14 17:00') # Tuesday 17:00
      result = calc.add_business_seconds(start, 7200) # 2 hours

      expected = tz.parse('2026-04-16 10:00') # Thursday 10:00, skipping Wed holiday
      expect(result).to eq(expected)
    end

    # Test 7: Midnight boundary
    it 'advances to next open from midnight' do
      start = tz.parse('2026-04-13 23:59') # Monday 23:59
      result = calculator.add_business_seconds(start, 3600)

      expected = tz.parse('2026-04-14 10:00') # Tuesday 10:00
      expect(result).to eq(expected)
    end

    # Test 9: Start before business hours
    it 'advances from before business hours' do
      start = tz.parse('2026-04-13 07:00') # Monday 07:00
      result = calculator.add_business_seconds(start, 3600) # 1 hour

      expected = tz.parse('2026-04-13 10:00') # Monday 10:00 (advance to 9, add 1h)
      expect(result).to eq(expected)
    end

    # Test 10: Start after business hours
    it 'advances from after business hours to next day' do
      start = tz.parse('2026-04-13 20:00') # Monday 20:00
      result = calculator.add_business_seconds(start, 3600) # 1 hour

      expected = tz.parse('2026-04-14 10:00') # Tuesday 10:00
      expect(result).to eq(expected)
    end

    # Test 11: Very long threshold (>1 week)
    it 'handles multi-week thresholds: 40 business hours' do
      # 40 hours at 9h/day = 4 full days + 4 hours
      # Start Monday 09:00 -> day1 Mon(9h) day2 Tue(9h) day3 Wed(9h) day4 Thu(9h) = 36h
      # 4h remaining -> Fri 09:00 + 4h = Fri 13:00
      start = tz.parse('2026-04-13 09:00') # Monday 09:00
      result = calculator.add_business_seconds(start, 40 * 3600)

      expected = tz.parse('2026-04-17 13:00') # Friday 13:00
      expect(result).to eq(expected)
    end
  end

  describe '#business_seconds_between' do
    # Test 6: Pause during business hours
    it 'counts business seconds within same day' do
      from = tz.parse('2026-04-13 14:00') # Monday
      to   = tz.parse('2026-04-13 16:00')
      expect(calculator.business_seconds_between(from, to)).to eq(7200)
    end

    # Test 12: Simple same-day
    it 'counts business seconds: Mon 10:00 to Mon 14:00 = 14400' do
      from = tz.parse('2026-04-13 10:00')
      to   = tz.parse('2026-04-13 14:00')
      expect(calculator.business_seconds_between(from, to)).to eq(14_400)
    end

    # Test 13: Cross-weekend
    it 'counts business seconds across weekend: Fri 17:00 to Mon 10:00' do
      from = tz.parse('2026-04-17 17:00') # Friday 17:00
      to   = tz.parse('2026-04-20 10:00') # Monday 10:00

      # Fri 17:00-18:00 = 3600, Sat/Sun = 0, Mon 09:00-10:00 = 3600 = total 7200
      expect(calculator.business_seconds_between(from, to)).to eq(7200)
    end

    # Test 5: Multi-day pause outside business hours
    it 'returns 0 for times entirely outside business hours' do
      from = tz.parse('2026-04-17 19:00') # Friday 19:00 (after close)
      to   = tz.parse('2026-04-20 08:00') # Monday 08:00 (before open)
      expect(calculator.business_seconds_between(from, to)).to eq(0)
    end

    it 'returns 0 when end is before start' do
      from = tz.parse('2026-04-13 14:00')
      to   = tz.parse('2026-04-13 10:00')
      expect(calculator.business_seconds_between(from, to)).to eq(0)
    end
  end

  # Test 8: 24/7 schedule (no business hours config -- handled in AttachService)
  # This test verifies the calculator works with a 24/7 schedule
  describe 'with a 24/7 schedule' do
    let(:all_day_schedule) do
      (0..6).each_with_object({}) { |d, h| h[d.to_s] = { 'open' => '00:00', 'close' => '23:59' } }
    end

    let(:twenty_four_seven_config) do
      Overlay::BusinessHoursConfig.new(
        name: '24/7',
        timezone: 'Asia/Kolkata',
        schedule: all_day_schedule,
        holidays: [],
        account: account
      )
    end

    let(:all_day_calc) { described_class.new(twenty_four_seven_config) }

    it 'adds seconds directly with 24/7 schedule' do
      start = tz.parse('2026-04-13 14:00')
      result = all_day_calc.add_business_seconds(start, 3600)
      expected = tz.parse('2026-04-13 15:00')
      expect(result).to eq(expected)
    end
  end
end
