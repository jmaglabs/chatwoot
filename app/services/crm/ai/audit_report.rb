# Relatório do dia of the daily audit (Agente de IA > Auditoria da IA): the
# overall score, the score of each criterion and of each attendant (people
# and AI agents), the improvement tips with their excerpt, the conversations
# with a low score and the call numbers. With agent_id, only that
# attendant's reviews (the "my summary" an attendant may see).
#
#   Crm::Ai::AuditReport.new(account, date: Date.yesterday).payload
#   Crm::Ai::AuditReport.evolution(account, days: 30) # => one row per day
class Crm::Ai::AuditReport
  TIPS_PER_AGENT = 3
  MAX_LOW = 20
  RECENT_DAYS = 30
  EVOLUTION_DAYS = [7, 30, 90].freeze

  def self.evolution(account, days:)
    days = EVOLUTION_DAYS.include?(days.to_i) ? days.to_i : RECENT_DAYS
    today = Time.current.in_time_zone(Crm::Ai::Budget.timezone_for(account)).to_date
    rows = CrmAiAuditReview.where(account_id: account.id, report_date: (today - days)..today).rated
                           .group(:report_date, :handled_by).pluck(:report_date, :handled_by, Arel.sql('AVG(score)'), Arel.sql('COUNT(*)'))
    rows.group_by(&:first).sort.map { |date, list| evolution_row(date, list) }
  end

  def self.evolution_row(date, list)
    total = list.sum(&:last)
    overall = list.sum { |row| row[2].to_f * row[3] } / total
    by = list.to_h { |_date, handled_by, avg, _count| [handled_by, avg.to_f.round(1)] }
    { date: date.iso8601, overall: overall.round(1), human: by['human'], ai: by['ai'], reviews: total }
  end

  def initialize(account, date:, agent_id: nil)
    @account = account
    @date = date
    @agent_id = agent_id
  end

  def payload
    { date: @date.iso8601, overall: average(rated), totals: totals, criteria: criteria_rows, agents: agent_rows,
      low: low_rows, days: recent_days }
  end

  private

  def reviews
    @reviews ||= begin
      scope = CrmAiAuditReview.where(account_id: @account.id, report_date: @date)
      scope = scope.where(agent_id: @agent_id, handled_by: 'human') if @agent_id
      scope.includes(:conversation).order(:id).to_a
    end
  end

  def rated
    @rated ||= reviews.select { |review| review.status == 'rated' }
  end

  def average(list)
    scores = list.filter_map(&:score)
    scores.empty? ? nil : (scores.sum / scores.size).to_f.round(1)
  end

  def totals
    calls = reviews.select { |review| review.channel == 'call' }
    missed = calls.select { |review| review.call_data['missed'] }
    { conversations: rated.count { |review| review.channel == 'conversation' }, calls: calls.size,
      calls_rated: with_status(calls, 'rated'), no_transcript: with_status(calls, 'no_transcript'),
      missed_calls: missed.size, callbacks: missed.count { |review| review.call_data['callback'] },
      errors: with_status(reviews, 'error'), no_customer: with_status(reviews, 'no_customer'),
      not_applicable: with_status(reviews, 'not_applicable') }
  end

  def with_status(list, status)
    list.count { |review| review.status == status }
  end

  def missed_without_callback(calls)
    calls.count { |review| review.call_data['missed'] && !review.call_data['callback'] }
  end

  def criteria
    @criteria ||= CrmAiAuditCriterion.where(account_id: @account.id).ordered.to_a
  end

  def criteria_rows(list = rated)
    criteria.filter_map do |criterion|
      points = list.filter_map { |review| review.scores[criterion.id.to_s] }
      next if points.empty?

      { id: criterion.id, name: criterion.name, scale: criterion.scale, score: (points.sum / points.size).to_f.round(1) }
    end
  end

  def agent_rows
    groups = reviews.reject { |review| without_score?(review) }.group_by { |review| agent_key(review) }
    groups.delete(nil)
    groups.map { |key, list| agent_row(key, list) }.sort_by { |row| [row[:score] || 11, row[:name].to_s] }
  end

  # A failed rating, or a conversation without one; a call always counts for who took it.
  def without_score?(review)
    review.status == 'error' || (review.channel == 'conversation' && review.status != 'rated')
  end

  def agent_key(review)
    return ['ai', review.crm_ai_agent_id] if review.handled_by == 'ai' && review.crm_ai_agent_id
    return ['human', review.agent_id] if review.agent_id

    ['human', 0]
  end

  def agent_row(key, list)
    type, id = key
    scored = list.select { |review| review.status == 'rated' }
    calls = list.select { |review| review.channel == 'call' }
    { type: type, id: id.nonzero?, name: name_of(type, id), score: average(scored), reviews: scored.size,
      calls: calls.size, missed_without_callback: missed_without_callback(calls),
      weakest: criteria_rows(scored).min_by { |row| row[:score] }&.slice(:id, :name, :score), tips: tips(scored) }
  end

  def tips(list)
    list.select { |review| review.improvement.present? }.sort_by { |review| [review.score.to_f, review.id] }
        .first(TIPS_PER_AGENT).map { |review| review_link(review).merge(text: review.improvement, excerpt: review.excerpt) }
  end

  def low_rows
    rated.select { |review| review.score.to_f < CrmAiAuditReview::LOW_SCORE }.sort_by { |review| [review.score.to_f, review.id] }
         .first(MAX_LOW).map do |review|
      review_link(review).merge(summary: review.summary, handled_by: review.handled_by,
                                agent_name: name_of(*agent_key(review)))
    end
  end

  def review_link(review)
    { review_id: review.id, score: review.score&.to_f, channel: review.channel, conversation_id: review.conversation&.display_id }
  end

  def name_of(type, id)
    return if id.to_i.zero?

    @names ||= {
      'human' => User.where(id: reviews.filter_map(&:agent_id).uniq).to_h { |user| [user.id, user.available_name] },
      'ai' => CrmAiAgent.where(account_id: @account.id, id: reviews.filter_map(&:crm_ai_agent_id).uniq).pluck(:id, :name).to_h
    }
    @names[type][id]
  end

  # Days with reviews, newest first, for the day picker.
  def recent_days
    scope = CrmAiAuditReview.where(account_id: @account.id)
    scope = scope.where(agent_id: @agent_id, handled_by: 'human') if @agent_id
    scope.distinct.order(report_date: :desc).limit(RECENT_DAYS).pluck(:report_date).map(&:iso8601)
  end
end
