# Picks when automated bubbles may go out of one inbox, following its
# CrmSendGuard:
#
# - minimum interval since the last bubble sent or queued in the inbox, plus a
#   random delay between random_delay_min_seconds and random_delay_max_seconds;
# - the sending window (hours and week days, in the guard's time zone). A window
#   that ends before it starts crosses midnight and belongs to the day it starts;
# - hourly and daily caps (rolling 1 hour / 24 hours), counting what was sent
#   and what is already queued in the inbox.
#
# A time that breaks a rule is pushed to the next allowed moment.
class Crm::Outbound::Scheduler
  MAX_STEPS = 1000
  CAPS = { hourly_cap: 1.hour, daily_cap: 1.day }.freeze

  def initialize(guard, now: Time.current, exclude_id: nil, rng: Random)
    @guard = guard
    @now = now
    @exclude_id = exclude_id
    @rng = rng
  end

  # Times for `count` new bubbles in order. Each planned bubble counts for the
  # next one (interval and caps).
  def plan(count)
    Array.new(count) do
      next_slot.tap { |time| busy_times << time }
    end
  end

  # Recheck under the inbox lock. Later reservations must not push a
  # delayed job to the back of the queue. Random delay was applied at enqueue.
  def delivery_time
    @delivery_time ||= begin
      sent = inbox_rows.sent.where('sent_at > ?', @now - 24.hours).pluck(:sent_at)
      time = sent.empty? ? @now : [@now, sent.max + @guard.min_interval_seconds.seconds].max
      next_window_time(push_for_caps(time, sent))
    end
  end

  def allowed_now?
    delivery_time <= @now && window_open?(@now)
  end

  def window_open?(time)
    local = time.in_time_zone(zone)
    minute = (local.hour * 60) + local.min
    start_minute = @guard.window_start_minutes
    end_minute = @guard.window_end_minutes

    return days.include?(local.wday) && minute >= start_minute && minute < end_minute unless @guard.overnight?
    return days.include?(local.wday) if minute >= start_minute
    return days.include?((local.wday - 1) % 7) if minute < end_minute

    false
  end

  # The first moment at or after `time` inside the sending window.
  def next_window_time(time)
    return time if window_open?(time)

    local_date = time.in_time_zone(zone).to_date
    (-1..8).each do |offset|
      date = local_date + offset
      next unless days.include?(date.wday)

      start = zone.local(date.year, date.month, date.day, @guard.window_start_minutes / 60, @guard.window_start_minutes % 60)
      return start if start > time && window_open?(start)
    end
    time
  end

  private

  def next_slot
    time = earliest_by_interval + random_delay
    MAX_STEPS.times do
      candidate = push_for_caps(next_window_time(time))
      return candidate if candidate == time

      time = candidate
    end
    time
  end

  def earliest_by_interval
    last = busy_times.max
    return @now if last.nil?

    [@now, last + @guard.min_interval_seconds.seconds].max
  end

  def random_delay
    return 0.seconds unless @guard.random_delay?

    @rng.rand(@guard.random_delay_min_seconds..@guard.random_delay_max_seconds).seconds
  end

  def push_for_caps(time, times = busy_times)
    CAPS.reduce(time) do |current, (field, period)|
      cap = @guard.public_send(field)
      cap.present? ? push_for_cap(current, cap, period, times) : current
    end
  end

  # Rolling window (time - period, time]: if it already holds `cap` bubbles,
  # wait until enough of them fall out of it.
  def push_for_cap(time, cap, period, times)
    in_period = times.select { |busy| busy > time - period && busy <= time }.sort
    return time if in_period.size < cap

    in_period[in_period.size - cap] + period
  end

  def busy_times
    @busy_times ||= inbox_rows.counting
                              .where('COALESCE(crm_outbound_messages.sent_at, crm_outbound_messages.scheduled_at) > ?', @now - 1.day)
                              .pluck(:status, :sent_at, :scheduled_at)
                              .map { |status, sent_at, scheduled_at| status == 'sent' ? sent_at : scheduled_at }
  end

  def inbox_rows
    rows = CrmOutboundMessage.where(inbox_id: @guard.inbox_id)
    @exclude_id ? rows.where.not(id: @exclude_id) : rows
  end

  def days
    @days ||= Array(@guard.window_days)
  end

  def zone
    @zone ||= @guard.time_zone
  end
end
