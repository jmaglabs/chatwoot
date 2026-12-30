# The ratings of the daily audit, for Análise > Registro de atividades: a list with filters and
# each rating at an address of its own. With agent_id, only the ones of that attendant (what an attendant
# may see, when the administrator shares them).
#
#   list = Crm::Ai::AuditReviews.new(account, agent_id: nil)
#   list.page({ since:, until_date:, channel:, handled_by:, score:, handler_id: }, 1) # => { payload:, meta: }
#   list.page({ conversation: 123, score: }, 1) # the ones of a conversation (display id) and of its calls, any day
#   list.find(12)                                                                    # => one, with everything
#   list.latest(1, per_page: 5, limit: 15)                                           # => { ratings:, meta: }
class Crm::Ai::AuditReviews
  PER_PAGE = 25
  # What each choice of "Nota" shows; an error was not rated yet, so it is only in 'unrated'.
  SCORES = {
    'rated' => ->(scope) { scope.rated },
    'low' => ->(scope) { scope.rated.where(score: ...CrmAiAuditReview::LOW_SCORE) },
    'unrated' => ->(scope) { scope.where.not(status: 'rated') }
  }.freeze

  def initialize(account, agent_id: nil)
    @account = account
    @agent_id = agent_id
  end

  def page(filters, number)
    scope = filtered(filters)
    count, average = scope.pick(Arel.sql('COUNT(*)'), Arel.sql('AVG(score)'))
    pages = [(count / PER_PAGE.to_f).ceil, 1].max
    number = number.to_i.clamp(1, pages)
    { payload: rows(scope.order(report_date: :desc, id: :desc).offset((number - 1) * PER_PAGE).limit(PER_PAGE)),
      meta: { count: count, average: average&.to_f&.round(1), page: number, pages: pages, per_page: PER_PAGE } }
  end

  # The `limit` newest ratings with a score, `per_page` at a time.
  def latest(number, per_page:, limit:)
    scope = reviews.rated
    count = [scope.count, limit].min
    pages = [(count / per_page.to_f).ceil, 1].max
    number = number.to_i.clamp(1, pages)
    offset = (number - 1) * per_page
    list = scope.order(report_date: :desc, id: :desc).offset(offset).limit([per_page, count - offset].min)
    { ratings: rows(list), meta: { count: count, page: number, pages: pages, per_page: per_page } }
  end

  # The whole rating, or nil when it is not of this account or of this attendant.
  def find(id)
    review = reviews.find_by(id: id)
    review && row(review).merge(details(review))
  end

  private

  def reviews
    scope = CrmAiAuditReview.where(account_id: @account.id)
    @agent_id ? scope.where(agent_id: @agent_id, handled_by: 'human') : scope
  end

  def filtered(filters)
    scope = chosen(filters)
    scope = scope.where(channel: filters[:channel]) if CrmAiAuditReview::CHANNELS.include?(filters[:channel])
    scope = handled(scope, filters[:handled_by], filters[:handler_id])
    SCORES.fetch(filters[:score], ->(all) { all }).call(scope)
  end

  def chosen(filters)
    return reviews.where(report_date: filters[:since]..filters[:until_date]) unless filters[:conversation]

    reviews.where(conversation_id: @account.conversations.where(display_id: filters[:conversation]).select(:id))
  end

  def handled(scope, type, id)
    return scope unless CrmAiAuditReview::HANDLERS.include?(type)

    scope = scope.where(handled_by: type)
    return scope if id.blank?

    scope.where((type == 'ai' ? :crm_ai_agent_id : :agent_id) => id)
  end

  def rows(scope)
    list = scope.preload(:agent, :crm_ai_agent, :subject, conversation: [:contact, :inbox]).to_a
    list.map { |review| row(review) }
  end

  def row(review)
    { id: review.id, date: review.report_date.iso8601, channel: review.channel, status: review.status, score: review.score&.to_f,
      handled_by: review.handled_by, agent_name: agent_name(review), summary: review.summary, call_data: review.call_data,
      contact_name: contact(review)&.name, inbox_name: inbox(review)&.name, conversation_id: review.conversation&.display_id,
      marked: review.reaudit_requested_at.present? }
  end

  def details(review)
    { improvement: review.improvement, excerpt: review.excerpt, criteria: criteria(review), call: call(review), rated_at: review.updated_at }
  end

  def agent_name(review)
    review.handled_by == 'ai' ? review.crm_ai_agent&.name : review.agent&.available_name
  end

  # A deleted call or conversation leaves the rating without them.
  def contact(review)
    review.conversation&.contact || review.subject.try(:contact)
  end

  def inbox(review)
    review.conversation&.inbox || review.subject.try(:inbox)
  end

  # The points of each criterion, in the order of the settings; a deleted one is left out.
  def criteria(review)
    CrmAiAuditCriterion.where(account_id: @account.id).ordered.filter_map do |criterion|
      points = review.scores[criterion.id.to_s]
      next if points.nil?

      { id: criterion.id, name: criterion.name, scale: criterion.scale, weight: criterion.weight, score: points.to_f }
    end
  end

  # Where the call opens in Ligações.
  def call(review)
    return if review.channel != 'call' || review.subject.nil?

    source = CallLogPresenter::MODELS.key(review.subject.class)
    { key: "#{source}-#{review.subject_id}", display_id: review.subject.display_id, started_at: review.subject.created_at }
  end
end
