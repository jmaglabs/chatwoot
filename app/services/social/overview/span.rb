# The days the overview of the social networks covers, in the time zone of the account (the last 7, 30 or 90, today
# included), and the same number of days right before them, to compare.
class Social::Overview::Span
  attr_reader :current, :previous

  delegate :zone, to: :current

  def initialize(account, days)
    @current = Crm::Ads::ReportPeriod.new(account, days: days)
    @previous = Crm::Ads::ReportPeriod.new(account, from: (@current.from - length).iso8601, to: (@current.from - 1).iso8601)
  end

  def length
    (current.to - current.from).to_i + 1
  end

  def data
    { days: length, from: current.from.iso8601, to: current.to.iso8601,
      previous_from: previous.from.iso8601, previous_to: previous.to.iso8601, time_zone: zone.tzinfo.name }
  end

  # The two halves as instants, for the columns with date and time.
  def both
    previous.times.begin...current.times.end
  end

  # A column with date and time, as the account sees it.
  def local(column)
    ActiveRecord::Base.sanitize_sql_array(["(#{column} AT TIME ZONE 'UTC' AT TIME ZONE ?)", zone.tzinfo.name])
  end

  def day(column)
    Arel.sql("date(#{local(column)})")
  end

  # One query for the two halves. measures: { name => [aggregate, condition] }, the condition being optional. Gives
  # { name => { value:, previous: } }, with nil where the aggregate had nothing to work on.
  def compare(relation, column, measures)
    values = relation.where(column => both).pick(*measures.values.flat_map { |aggregate, condition| halves(column, aggregate, condition) })
    measures.keys.zip(values.each_slice(2)).to_h { |name, (value, previous)| [name, { value: value, previous: previous }] }
  end

  private

  def halves(column, aggregate, condition)
    ['>=', '<'].map do |operator|
      half = ActiveRecord::Base.sanitize_sql_array(["#{column} #{operator} ?", current.times.begin])
      Arel.sql("#{aggregate} FILTER (WHERE #{[half, condition].compact.join(' AND ')})")
    end
  end
end
