# Monthly CRM AI budget of an account. The month is the calendar month in the
# account time zone (reporting time zone, falling back to America/Sao_Paulo).
# Amounts are account currency cents (BRL); spent values keep 6 decimals.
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

  # Dispatches crm_ai.budget_threshold_reached once per month, the first time
  # spending reaches the alert threshold. Safe under concurrency: only the
  # process that stamps threshold_alerted_at dispatches.
  def check_threshold!
    return false unless settings.persisted? && threshold_reached?

    month_start = month_range.begin
    claimed = CrmAiSetting.where(id: settings.id)
                          .where('threshold_alerted_at IS NULL OR threshold_alerted_at < ?', month_start)
                          .update_all(threshold_alerted_at: @now, updated_at: @now) # rubocop:disable Rails/SkipsModelValidations
    return false if claimed.zero?

    Rails.configuration.dispatcher.dispatch(
      Events::Types::CRM_AI_BUDGET_THRESHOLD_REACHED, @now,
      account: account, percent_used: percent_used, budget_cents: budget_cents,
      spent_cents: spent_this_month_cents.to_f, threshold_percent: settings.alert_threshold_percent
    )
    true
  end

  # Clears the memoized spending after a new usage row.
  def reload
    @spent_this_month_cents = nil
    self
  end
end
