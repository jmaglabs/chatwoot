# Days of the ads report, in the time zone of the account: the last 7, 30 or 90
# days (today included) or two chosen dates, up to MAX_DAYS.
class Crm::Ads::ReportPeriod
  PRESETS = [7, 30, 90].freeze
  DEFAULT_DAYS = 30
  MAX_DAYS = 366

  attr_reader :zone, :from, :to

  def initialize(account, days: nil, from: nil, to: nil)
    @zone = ActiveSupport::TimeZone[CrmGoal.timezone_for(account)]
    first, last = [parse(from), parse(to)].compact.minmax
    if parse(from) && parse(to)
      @to = last
      @from = [first, last - (MAX_DAYS - 1)].max
    else
      preset = Integer(days, exception: false)
      @to = @zone.today
      @from = @to - ((PRESETS.include?(preset) ? preset : DEFAULT_DAYS) - 1)
    end
  end

  def dates
    from..to
  end

  # The same days as instants, for the columns with date and time.
  def times
    from.in_time_zone(zone)...(to + 1).in_time_zone(zone)
  end

  private

  def parse(value)
    Date.iso8601(value.to_s)
  rescue Date::Error
    nil
  end
end
