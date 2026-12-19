# When an AI agent answers (CrmAiAgent#schedule): one shift per weekday, in the
# time zone of the account (reporting_timezone, else São Paulo).
#
#   schedule = [nil, { 'start' => '08:00', 'end' => '18:00' }, ...]  # 7 days, Sunday first; nil = closed
#
# A shift whose end is not after its start ends the next day (22:00-02:00) and
# belongs to the day it starts; 00:00-00:00 is the whole day, and an end at 23:59
# lasts until midnight. With closed_on_holidays, a shift that starts on a
# national holiday (Crm::Holidays) does not happen.
#
# No schedule, or one that cannot be read, means always: a broken setting never
# silences the agent.
class Crm::AiAgents::Schedule
  DAYS = 7
  DAY_MINUTES = 1440
  TIME = /\A([01]\d|2[0-3]):[0-5]\d\z/
  # How far it looks for the next opening or the last closing.
  HORIZON = 15

  # The value as it is saved: 7 days, each nil or { 'start', 'end' }. nil when
  # it is blank or wrong (the model tells which).
  def self.normalize(value)
    days = value.is_a?(Hash) ? value['days'] || value[:days] : value
    return unless days.is_a?(Array) && days.size == DAYS

    days.map { |day| normalize_day(day) }
  end

  def self.normalize_day(day)
    return if day.blank?

    day = day.to_h.stringify_keys
    { 'start' => day['start'].to_s.strip, 'end' => day['end'].to_s.strip }
  end

  def self.valid?(days)
    days.is_a?(Array) && days.size == DAYS && days.compact.any? &&
      days.compact.all? { |day| TIME.match?(day['start']) && TIME.match?(day['end']) }
  end

  def self.time_zone(account)
    [account&.reporting_timezone, CrmSendGuard::DEFAULT_TIMEZONE].filter_map { |name| ActiveSupport::TimeZone[name] if name.present? }.first
  end

  def initialize(agent)
    @days = agent.schedule
    @holidays = agent.closed_on_holidays?
    @zone = self.class.time_zone(agent.account)
  end

  attr_reader :zone

  # False only for a schedule that can be read and leaves this moment out.
  def open?(time = Time.current)
    !active? || shifts_around(time).any? { |from, to| from <= time && time < to }
  end

  # When it opens next: `time` itself when open, nil when it never does.
  def next_opening(time = Time.current)
    return time if open?(time)

    shift = shifts_from(time).find { |_from, to| to > time }
    shift && [shift.first, time].max
  end

  # When the closed period around `time` started: the end of the last shift
  # (or, without one in the horizon, the start of the horizon).
  def closed_since(time = Time.current)
    ended = shifts_from(time - HORIZON.days).map(&:last).select { |to| to <= time }.max
    ended || (time - HORIZON.days)
  end

  def active?
    self.class.valid?(@days)
  end

  private

  def shifts_around(time)
    date = time.in_time_zone(@zone).to_date
    [date - 1, date].filter_map { |day| shift(day) }
  end

  def shifts_from(time)
    date = time.in_time_zone(@zone).to_date - 1
    (0..(HORIZON * 2)).filter_map { |offset| shift(date + offset) }
  end

  # [from, to) of the shift that starts on `date`, or nil.
  def shift(date)
    day = @days[date.wday]
    return if day.nil? || (@holidays && Crm::Holidays.holiday?(date))

    from = minutes(day['start'])
    to = day['end'] == '23:59' ? DAY_MINUTES : minutes(day['end'])
    to += DAY_MINUTES if to <= from
    midnight = @zone.local(date.year, date.month, date.day)
    [midnight + from.minutes, midnight + to.minutes]
  end

  def minutes(text)
    hours, mins = text.split(':').map(&:to_i)
    (hours * 60) + mins
  end
end
