# Cards of the Visão geral that open another page: missed calls (Ligações), AI
# alerts (Central de alertas) and AI failures (Execuções). Each number uses the
# scope of the page it opens, so the card and the page agree. nil hides the
# card: the person cannot open the page, or the feature is off or not in use.
class Notification::InboxSummaryCards
  # The "Últimos 7 dias" of the Ligações page: today and the 6 days before it.
  MISSED_CALLS_DAYS = 7
  # The default period of the Execuções page.
  AI_FAILURES_DAYS = 7

  def initialize(user, account, time_zone)
    @user = user
    @account = account
    @time_zone = time_zone
  end

  def perform
    { missed_calls: missed_calls, ai_alerts: ai_alerts, ai_failures: ai_failures }
  end

  private

  def missed_calls
    return unless VoiceCallAccess.new(@account, @user).available?

    since = (Time.current.in_time_zone(@time_zone) - (MISSED_CALLS_DAYS - 1).days).beginning_of_day
    CallLogFinder.new(account: @account, user: @user, params: { situation: CallLogFinder::UNRETURNED, since: since.to_i }).totals[:total]
  end

  # New alerts, as the sidebar badge: conversations passed by the AI, cases nobody took and the limit of AI spending.
  def ai_alerts
    return unless ai_on?

    scope = Crm::AiAlertScope.new(@account, @user)
    count = scope.handoffs.alerts.count + scope.budget.count
    count += scope.cases.unacknowledged.count if AccountModules.enabled?(@account, 'support_cases')
    count if count.positive? || ai_in_use?
  end

  def ai_failures
    return unless ai_on? && CrmAiRunPolicy.new({ user: @user, account: @account, account_user: account_user }, CrmAiRun).index?

    count = CrmAiRun.where(account_id: @account.id, created_at: AI_FAILURES_DAYS.days.ago..).with_failure.count
    count if count.positive? || ai_in_use?
  end

  def ai_on?
    @ai_on ||= AccountModules.enabled?(@account, 'ai_agents')
  end

  def ai_in_use?
    return @ai_in_use if defined?(@ai_in_use)

    @ai_in_use = CrmAiAgent.exists?(account_id: @account.id)
  end

  def account_user
    @user.account_users.find_by(account_id: @account.id)
  end
end
