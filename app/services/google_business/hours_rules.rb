# What Google takes in the opening hours of a profile, checked before anything goes.
# https://developers.google.com/my-business/reference/businessinformation/rest/v1/accounts.locations
module GoogleBusiness::HoursRules
  TIME = /\A([01]\d|2[0-3]):([0-5]\d)\z/
  DAY = 24 * 60
  WEEK = 7 * DAY
  # A special day may go on until 11:59 of the next one.
  SPECIAL_END = '12:00'.freeze

  module_function

  # rows: of GoogleBusiness::Hours.
  def check_week(rows)
    check_times(rows)
    refuse(:hours_invalid) unless rows.all? { |row| GoogleBusiness::Hours::DAYS.include?(row[:day]) && !empty?(row) }
    refuse(:hours_overlap) if overlap?(rows.map { |row| span(GoogleBusiness::Hours::DAYS.index(row[:day]) * DAY, row) }, week: true)
  end

  def check_dates(rows, today)
    refuse(:special_past) if rows.any? { |row| row[:date] < today }
    refuse(:special_repeated) if closed_twice?(rows)
  end

  def check_special(rows)
    check_times(rows)
    refuse(:special_too_long) if rows.any? { |row| too_long?(row) }
    refuse(:special_repeated) if overlap?(rows.map { |row| span(row[:date].jd * DAY, row) })
  end

  def check_times(rows)
    refuse(:hours_invalid) unless rows.all? { |row| [row[:opens], row[:closes]].all? { |text| TIME.match?(text.to_s) } }
  end

  # The end of the day is written like its start.
  def empty?(row)
    row[:opens] == row[:closes] && row[:opens] != GoogleBusiness::Hours::MIDNIGHT
  end

  def too_long?(row)
    row[:opens] == row[:closes] || (GoogleBusiness::Hours.next_day?(row) && row[:closes] >= SPECIAL_END)
  end

  # A day that does not open has nothing else.
  def closed_twice?(rows)
    rows.group_by { |row| row[:date] }.values.any? { |same_day| same_day.many? && same_day.any? { |row| row[:closed] } }
  end

  def overlap?(spans, week: false)
    spans = spans.sort
    return true if spans.each_cons(2).any? { |before, after| before.last > after.first }

    week && spans.any? && spans.last.last - WEEK > spans.first.first
  end

  def span(start, row)
    opens, closes = [row[:opens], row[:closes]].map { |text| GoogleBusiness::Hours.minutes(text) }
    [start + opens, start + closes + (closes <= opens ? DAY : 0)]
  end

  def refuse(reason)
    raise GoogleBusiness::Error, reason
  end
end
