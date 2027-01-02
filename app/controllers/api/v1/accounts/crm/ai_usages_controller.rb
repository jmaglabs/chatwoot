# Latest CRM AI calls of the account (no prompt or response text is stored).
# Administrators only. 50 per page, newest first; filters: feature, month (YYYY-MM).
class Api::V1::Accounts::Crm::AiUsagesController < Api::V1::Accounts::Crm::BaseController
  # The AI of the account (keys, main AI, budget and usage) serves every system.
  account_system :any
  requires_account_module :ai_agents
  PER_PAGE = 50
  MONTH_FORMAT = /\A(\d{4})-(0[1-9]|1[0-2])\z/

  def index
    authorize CrmAiSetting, :index?
    @page = [params[:page].to_i, 1].max
    rows = usage_scope.offset((@page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
    @next_page = rows.size > PER_PAGE ? @page + 1 : nil
    @usages = rows.first(PER_PAGE)
  end

  private

  def usage_scope
    rows = CrmAiUsage.where(account_id: Current.account.id).includes(:conversation).recent_first
    rows = rows.where(feature: params[:feature]) if params[:feature].present?
    range = month_range
    range ? rows.created_between(range) : rows
  end

  def month_range
    match = MONTH_FORMAT.match(params[:month].to_s)
    return unless match

    zone = ActiveSupport::TimeZone[Crm::Ai::Budget.timezone_for(Current.account)]
    start = zone.local(match[1].to_i, match[2].to_i, 1)
    start..start.end_of_month
  end
end
