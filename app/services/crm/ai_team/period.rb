# The period a question is about, read from its words (pt-BR and en), in the
# account time zone. Without a period in the question: the last 30 days.
#
#   Crm::AiTeam::Period.parse('quantas conversas hoje?', account) # => #<Period key="today" ...>
class Crm::AiTeam::Period
  attr_reader :key, :range

  DEFAULT = 'last_30_days'.freeze
  # Checked in this order: the first match wins.
  PATTERNS = [
    ['yesterday', /\b(ontem|yesterday)\b/i],
    ['today', /\b(hoje|today|agora)\b/i],
    ['this_week', /\b(esta|essa|nesta|nessa|desta|dessa)\s+semana\b|\bthis week\b/i],
    ['last_7_days', /\b(7|sete)\s+dias\b|\bsemana passada\b|(?<![[:alpha:]])(ultima|última)\s+semana\b|\blast (7 days|week)\b/i],
    ['this_month', /\b(este|esse|neste|nesse|deste|desse)\s+m[eê]s(?![[:alpha:]])|\bthis month\b/i],
    ['last_month', /\bm[eê]s passado\b|(?<![[:alpha:]])(ultimo|último)\s+m[eê]s(?![[:alpha:]])|\blast month\b/i],
    ['last_90_days', /\b(90|noventa)\s+dias\b|\b(3|tr[eê]s)\s+meses\b|\btrimestre\b|\bquarter\b/i],
    ['last_30_days', /\b(30|trinta)\s+dias\b|\blast 30 days\b/i]
  ].freeze

  def self.parse(text, account, now: Time.current)
    key = PATTERNS.find { |_key, pattern| pattern.match?(text.to_s) }&.first || DEFAULT
    new(key, account, now: now)
  end

  def initialize(key, account, now: Time.current)
    @key = key
    @now = now.in_time_zone(Crm::AiTeam.timezone(account))
    @range = build_range
  end

  # The period of the same length just before, to compare.
  def previous_range
    length = range.end - range.begin
    (range.begin - length)...range.begin
  end

  def label
    I18n.t("crm_ai_team.periods.#{key}")
  end

  private

  # From the start of the period to now, except yesterday and last month (whole, end excluded).
  def build_range
    today = @now.beginning_of_day
    return (today - 1.day)...today if key == 'yesterday'
    return (@now.beginning_of_month - 1.month)...@now.beginning_of_month if key == 'last_month'

    start_of(today)..@now
  end

  def start_of(today)
    {
      'today' => today, 'this_week' => @now.beginning_of_week, 'last_7_days' => today - 6.days,
      'this_month' => @now.beginning_of_month, 'last_90_days' => today - 89.days
    }.fetch(key, today - 29.days)
  end
end
