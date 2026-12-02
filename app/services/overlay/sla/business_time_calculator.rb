# frozen_string_literal: true

module Overlay
  module Sla
    class BusinessTimeCalculator
      def initialize(business_hours_config)
        @config = business_hours_config
        @tz = ActiveSupport::TimeZone[@config.timezone]
      end

      # Add business seconds to start_time, returning the deadline.
      # Algorithm:
      # 1. If start outside business hours, advance to next open time
      # 2. Calculate remaining seconds in current business day
      # 3. If threshold fits within today, return start + threshold
      # 4. Otherwise, subtract today's remaining, advance to next day, repeat
      def add_business_seconds(start_time, seconds)
        current = start_time.in_time_zone(@tz)
        remaining = seconds

        current = advance_to_next_open(current) unless during_business_hours?(current)

        365.times do
          today_remaining = seconds_until_close(current)
          if remaining <= today_remaining
            return current + remaining.seconds
          end

          remaining -= today_remaining
          current = advance_to_next_open(next_day_start(current))
        end

        raise 'BusinessTimeCalculator: exceeded 365 iterations'
      end

      # How many business seconds elapsed between two times
      def business_seconds_between(start_time, end_time)
        from = start_time.in_time_zone(@tz)
        to = end_time.in_time_zone(@tz)
        return 0 if to <= from

        total = 0
        current = from
        current = advance_to_next_open(current) unless during_business_hours?(current)

        365.times do
          break if current >= to

          close_today = close_time_for(current.to_date)
          if to <= close_today
            total += (to - current).to_i
            break
          else
            total += (close_today - current).to_i
            current = advance_to_next_open(next_day_start(current))
          end
        end

        total
      end

      private

      def during_business_hours?(time)
        @config.open_at?(time)
      end

      def advance_to_next_open(time)
        current = time
        365.times do
          day_config = @config.schedule[current.to_date.wday.to_s]
          if day_config.present? && !@config.holidays.include?(current.to_date)
            open_time = @tz.parse("#{current.to_date} #{day_config['open']}")
            return [current, open_time].max if current < close_time_for(current.to_date)
          end
          current = next_day_start(current)
        end
        raise 'BusinessTimeCalculator: no open business day found within 365 days'
      end

      def seconds_until_close(time)
        close = close_time_for(time.to_date)
        [(close - time).to_i, 0].max
      end

      def close_time_for(date)
        day_config = @config.schedule[date.wday.to_s]
        # Closed day: collapse to midnight *in the config timezone*. Using
        # Date#beginning_of_day here would anchor to Time.zone (the process
        # zone), which on a non-IST host shifts the instant across midnight.
        return @tz.parse(date.to_s) if day_config.nil?

        @tz.parse("#{date} #{day_config['close']}")
      end

      def next_day_start(time)
        # Midnight of the next calendar day, *in the config timezone*.
        # NOTE: do NOT use `Date#beginning_of_day` — it resolves against the
        # process Time.zone, so on a host whose Time.zone is east of IST
        # (e.g. CI runner at +10/+11) the resulting instant rolls back to the
        # previous IST day and advance_to_next_open never converges.
        @tz.parse((time.to_date + 1.day).to_s)
      end
    end
  end
end
