# Monthly CRM AI budget of an account. The month is the calendar month in the
# account time zone (reporting time zone, falling back to America/Sao_Paulo).
# Amounts are US dollar cents; spent values keep 6 decimals.
# The budget is optional: none (nil) means calls are not limited, since the
# account pays its own provider key.
class Crm::Ai::Budget
  DEFAULT_TIMEZONE = 'America/Sao_Paulo'.freeze

  attr_reader :account, :settings

  def initialize(account, settings: nil, now: Time.current)
    @account = account
    @settings = settings || CrmAiSetting.for(account)
    @now = now
  end

  def self.timezone_for(account)
    name = account.reporting_timezone.presence
    name && ActiveSupport::TimeZone[name] ? name : DEFAULT_TIMEZONE
  end

  # First day of the month of the budget, as saved in the alerts.
  def self.current_month(account)
    Time.current.in_time_zone(timezone_for(account)).to_date.beginning_of_month
  end

  def timezone
    self.class.timezone_for(account)
  end

  def month_range
    @now.in_time_zone(timezone).all_month
  end

  def budget_cents
    settings.monthly_budget_cents
  end

  def spent_this_month_cents
    @spent_this_month_cents ||= CrmAiUsage.where(account_id: account.id).created_between(month_range).sum(:cost_cents).to_d
  end

  def remaining_cents
    return if budget_cents.blank?

    [budget_cents.to_d - spent_this_month_cents, 0.to_d].max
  end

  def allowed?(estimated_cents = 0)
    return true if budget_cents.blank?
    return false if budget_cents <= 0

    spent_this_month_cents + estimated_cents.to_d <= budget_cents
  end

  def percent_used
    return if budget_cents.blank? || budget_cents <= 0

    (spent_this_month_cents * 100 / budget_cents).round(1).to_f
  end

  # Exact comparison: percent_used is rounded for display only.
  def threshold_reached?
    return false if budget_cents.blank? || budget_cents <= 0

    spent_this_month_cents * 100 >= budget_cents.to_d * settings.alert_threshold_percent
  end

  # Alerts the administrators once per month when spending reaches the alert threshold
  # (CrmAiBudgetAlert), and once more when it uses up the limit.
  def check_threshold!
    return false unless settings.persisted? && threshold_reached?

    alert!(spent_this_month_cents >= budget_cents ? CrmAiBudgetAlert::LIMIT_REACHED : settings.alert_threshold_percent)
  end

  # A call was refused: the estimate of a call does not fit any more, even when the spending is a little
  # below the limit. That is when the AI stops.
  def limit_reached!
    settings.persisted? && budget_cents.to_i.positive? && alert!(CrmAiBudgetAlert::LIMIT_REACHED)
  end

  # Clears the memoized spending after a new usage row.
  def reload
    @spent_this_month_cents = nil
    self
  end

  private

  def alert!(percent)
    CrmAiBudgetAlert.raise_once(account, month: month_range.begin.to_date, percent: percent, budget_cents: budget_cents,
                                         spent_cents: spent_this_month_cents)
  end
end
