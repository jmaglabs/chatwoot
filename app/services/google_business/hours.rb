# The opening hours of a profile between Google and the page "Perfil", which writes "09:00" and has one row for each time the business
# opens. One that closes at "00:00" closes at the end of the day; one that closes before it opens, on the next day.
# https://developers.google.com/my-business/reference/businessinformation/rest/v1/accounts.locations
module GoogleBusiness::Hours
  DAYS = %w[monday tuesday wednesday thursday friday saturday sunday].freeze
  MIDNIGHT = '00:00'.freeze

  module_function

  # [{ day: 'monday', opens: '09:00', closes: '18:00' }, ...]
  def rows(periods)
    periods.map { |period| { day: period['openDay'].to_s.downcase, opens: text(period['openTime']), closes: text(period['closeTime']) } }
  end

  # Whether the rows say all of it. Google also takes one opening of many days, which only its own screen can change.
  def simple?(periods)
    periods.all? do |period|
      opens, closes = [period['openTime'], period['closeTime']].map { |time| minutes(text(time)) }
      gap = (DAYS.index(period['closeDay'].to_s.downcase).to_i - DAYS.index(period['openDay'].to_s.downcase).to_i) % 7
      gap.zero? ? (period['closeTime'].to_h['hours'] == 24 || closes > opens) : (gap == 1 && (closes < opens || [opens, closes] == [0, 0]))
    end
  end

  def special_rows(periods)
    periods.map do |period|
      closed = period['closed'] == true
      { date: iso(period['startDate']), closed: closed, opens: (text(period['openTime']) unless closed),
        closes: (text(period['closeTime']) unless closed) }
    end
  end

  def periods(rows)
    GoogleBusiness::HoursRules.check_week(rows)
    rows.map do |row|
      close_day = next_day?(row) ? DAYS[(DAYS.index(row[:day]) + 1) % 7] : row[:day]
      { openDay: row[:day].upcase, openTime: time(row[:opens]), closeDay: close_day.upcase, closeTime: closing(row) }
    end
  end

  # today: on the clock of the business.
  def special_periods(rows, today:)
    rows = rows.map { |row| row.merge(date: date(row[:date])) }
    GoogleBusiness::HoursRules.check_dates(rows, today)
    GoogleBusiness::HoursRules.check_special(rows.reject { |row| row[:closed] })
    rows.sort_by { |row| [row[:date], row[:opens].to_s] }.map { |row| special_period(row) }
  end

  def special_period(row)
    return { startDate: parts(row[:date]), closed: true } if row[:closed]

    last_day = next_day?(row) ? row[:date] + 1 : row[:date]
    { startDate: parts(row[:date]), openTime: time(row[:opens]), endDate: parts(last_day), closeTime: closing(row) }
  end

  def next_day?(row)
    row[:closes] != MIDNIGHT && row[:closes] < row[:opens]
  end

  def closing(row)
    row[:closes] == MIDNIGHT ? { hours: 24 } : time(row[:closes])
  end

  def time(text)
    hours, minutes = text.split(':').map(&:to_i)
    { hours: hours, minutes: minutes }
  end

  # Google leaves out what is zero.
  def text(time)
    format('%<hours>02d:%<minutes>02d', hours: time.to_h['hours'].to_i % 24, minutes: time.to_h['minutes'].to_i)
  end

  def minutes(text)
    hours, minutes = text.split(':').map(&:to_i)
    (hours * 60) + minutes
  end

  def date(text)
    Date.iso8601(text.to_s)
  rescue Date::Error
    raise GoogleBusiness::Error, :hours_invalid
  end

  def iso(date)
    format('%<year>04d-%<month>02d-%<day>02d', **date.to_h.symbolize_keys.slice(:year, :month, :day).reverse_merge(year: 0, month: 0, day: 0))
  end

  def parts(date)
    { year: date.year, month: date.month, day: date.day }
  end
end
