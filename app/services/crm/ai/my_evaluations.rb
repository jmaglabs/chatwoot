# "Minhas avaliações" of the Visão geral: the ratings the AI gave to what one person attended. The average
# of the last 30 days and of all of them, their 15 latest (5 a page) and the suggestions written from them.
#
#   Crm::Ai::MyEvaluations.new(account, user).payload(page)
class Crm::Ai::MyEvaluations
  RECENT_DAYS = 30
  LATEST = 15
  PER_PAGE = 5

  def initialize(account, user)
    @account = account
    @user = user
  end

  def payload(page)
    { available: true, user_id: @user.id, recent: average(recent).merge(days: RECENT_DAYS), total: average(ratings) }
      .merge(Crm::Ai::AuditReviews.new(@account, agent_id: @user.id).latest(page, per_page: PER_PAGE, limit: LATEST))
      .merge(coaching: Crm::Ai::EvaluationCoaching.new(@account, @user).current)
  end

  private

  def ratings
    CrmAiAuditReview.rated.where(account_id: @account.id, agent_id: @user.id, handled_by: 'human')
  end

  def recent
    today = Time.current.in_time_zone(Crm::Ai::Budget.timezone_for(@account)).to_date
    ratings.where(report_date: (today - (RECENT_DAYS - 1))..today)
  end

  def average(scope)
    count, value = scope.pick(Arel.sql('COUNT(*)'), Arel.sql('AVG(score)'))
    { count: count, average: value&.to_f&.round(1) }
  end
end
