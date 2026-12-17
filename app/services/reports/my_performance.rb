# "Meu desempenho" in the Visão geral: numbers of the signed-in user only.
# Every query is scoped to the account and to the given user; nothing here
# accepts another user id, so an agent cannot read a colleague's numbers.
#
#   csat           average rating (1-5), satisfied % (ratings 4 and 5, as the
#                  CSAT report) and how many ratings in the period
#   latest         last ratings received, with contact and conversation
#   resolved       conversations resolved by the user (reporting events)
#   first_response average first response time, in seconds
#   resolution     average resolution time, in seconds
#   open_now       open conversations assigned to the user right now
class Reports::MyPerformance
  PERIODS = { '24h' => 24.hours, '7d' => 7.days, '30d' => 30.days }.freeze
  DEFAULT_PERIOD = '7d'.freeze
  LATEST_LIMIT = 5
  PER_PAGE = 20

  attr_reader :period

  def initialize(user, account, period = nil)
    @user = user
    @account = account
    @period = PERIODS.key?(period.to_s) ? period.to_s : DEFAULT_PERIOD
  end

  def summary
    {
      period: period,
      since: since.iso8601,
      csat: csat,
      latest_ratings: ratings.limit(LATEST_LIMIT).map { |response| rating_json(response) },
      resolved_count: events('conversation_resolved').count,
      avg_first_response_time: average('first_response'),
      avg_resolution_time: average('conversation_resolved'),
      open_assigned_count: @account.conversations.open.where(assignee_id: @user.id).count
    }
  end

  def ratings_page(page)
    page = [page.to_i, 1].max
    {
      period: period,
      count: csat_responses.count,
      page: page,
      per_page: PER_PAGE,
      ratings: ratings.offset((page - 1) * PER_PAGE).limit(PER_PAGE).map { |response| rating_json(response) }
    }
  end

  private

  def since
    @since ||= PERIODS.fetch(period).ago
  end

  def range
    since..Time.current
  end

  def csat_responses
    CsatSurveyResponse.where(account_id: @account.id, assigned_agent_id: @user.id, created_at: range)
  end

  def ratings
    csat_responses.includes(:contact, :conversation).order(created_at: :desc, id: :desc)
  end

  def csat
    counts = csat_responses.group(:rating).count
    total = counts.values.sum
    return { average: nil, satisfied_percent: nil, count: 0 } if total.zero?

    sum = counts.sum { |rating, count| rating * count }
    satisfied = counts.slice(4, 5).values.sum
    { average: (sum.to_f / total).round(1), satisfied_percent: (satisfied * 100.0 / total).round, count: total }
  end

  def events(name)
    ReportingEvent.where(account_id: @account.id, user_id: @user.id, name: name, created_at: range)
  end

  def average(name)
    events(name).average(:value)&.to_f&.round
  end

  def rating_json(response)
    {
      id: response.id,
      rating: response.rating,
      feedback_message: response.feedback_message,
      created_at: response.created_at.to_i,
      conversation_id: response.conversation&.display_id,
      contact: { id: response.contact_id, name: response.contact&.name }
    }
  end
end
