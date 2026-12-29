# Auditoria da IA > Conversas: the conversations of an account answered in a
# period (a public reply of a person or of an AI agent, as the daily audit
# reads them) and the audit of each one in that period. The state comes from
# the latest review of the period (one of a later day counts when it also read a day of the period):
#   none     no review in the period, or the rating failed;
#   audited  rated (or without a score: a call without a transcript, no words of the
#            customer or no criterion that applies);
#   marked   an administrator asked for it to be rated again.
# Days are days of the account time zone, like the report_date of a review.
#
#   period = Crm::Ai::AuditConversations.new(account, since: Date.new(2026, 12, 1), until_date: Date.new(2026, 12, 20))
#   period.page('none', 1)        # => { payload: [...], meta: { counts:, page:, pages: } }
#   period.targets                # => [[conversation_id, day], ...] the ones without an audit or marked
#   period.targets([12, 13])      # => only those, when they still need an audit
#   period.mark([12], marked: true)
#
# A target is rated on its latest day with a reply in the period, or on the
# day of its marked review (the same review is rated again).
class Crm::Ai::AuditConversations
  STATES = %w[none marked audited all].freeze
  PER_PAGE = 25
  MAX_PER_RUN = 200
  MAX_DAYS = 366
  RUN_KIND = 'audit_on_demand'.freeze
  CONDITIONS = {
    'none' => "audit_latest.review_id IS NULL OR (audit_latest.status = 'error' AND audit_latest.reaudit_requested_at IS NULL)",
    'marked' => 'audit_latest.reaudit_requested_at IS NOT NULL',
    'audited' => "audit_latest.status <> 'error' AND audit_latest.reaudit_requested_at IS NULL",
    'pending' => "audit_latest.review_id IS NULL OR audit_latest.status = 'error' OR audit_latest.reaudit_requested_at IS NOT NULL",
    'all' => 'TRUE'
  }.freeze
  NEWEST_FIRST = Arel.sql('audit_replies.last_reply_at DESC, conversations.id DESC')

  attr_reader :since, :until_date

  def initialize(account, since:, until_date:)
    @account = account
    @since = since
    @until_date = until_date
  end

  def zone
    @zone ||= ActiveSupport::TimeZone[Crm::Ai::Budget.timezone_for(@account)]
  end

  def range
    zone.local(@since.year, @since.month, @since.day)..zone.local(@until_date.year, @until_date.month, @until_date.day).end_of_day
  end

  def counts
    @counts ||= STATES.zip(base.reorder(nil).pick(*STATES.map { |state| Arel.sql("COUNT(*) FILTER (WHERE #{CONDITIONS[state]})") }))
                      .to_h { |state, count| [state.to_sym, count.to_i] }
  end

  def page(state, number)
    state = STATES.include?(state) ? state : 'none'
    pages = [(counts[state.to_sym] / PER_PAGE.to_f).ceil, 1].max
    number = number.to_i.clamp(1, pages)
    rows = page_rows(state, number)
    reviews = CrmAiAuditReview.where(id: rows.filter_map(&:audit_review_id)).index_by(&:id)
    { payload: rows.map { |conversation| row(conversation, reviews[conversation.audit_review_id]) },
      meta: { state: state, counts: counts, page: number, pages: pages, per_page: PER_PAGE } }
  end

  # The conversations to rate (ids: only those), newest first, at most MAX_PER_RUN.
  def targets(ids = nil)
    list = scope('pending')
    list = list.where(id: ids) unless ids.nil?
    list.reorder(NEWEST_FIRST).limit(MAX_PER_RUN)
        .pluck(Arel.sql('conversations.id'), Arel.sql('audit_replies.last_reply_at'), Arel.sql('audit_latest.report_date'),
               Arel.sql('audit_latest.reaudit_requested_at'))
        .map { |id, last_reply_at, day, marked_at| [id, marked_at ? day.to_date : last_reply_at.in_time_zone(zone).to_date] }
  end

  # How many conversations still need an audit in the period (more than one run may take).
  def pending_count
    counts[:none] + counts[:marked]
  end

  # Marks (or unmarks) the latest review of the period of each conversation.
  def mark(ids, marked:)
    review_ids = scope('all').where(id: ids).where.not(audit_latest: { review_id: nil }).pluck(Arel.sql('audit_latest.review_id'))
    CrmAiAuditReview.where(id: review_ids).update_all( # rubocop:disable Rails/SkipsModelValidations
      reaudit_requested_at: marked ? Time.current : nil, updated_at: Time.current
    )
  end

  private

  def page_rows(state, number)
    scope(state).reorder(NEWEST_FIRST).offset((number - 1) * PER_PAGE).limit(PER_PAGE)
                .select('conversations.*, audit_replies.last_reply_at AS audit_last_reply_at, audit_latest.review_id AS audit_review_id')
                .preload(:contact, :inbox, :assignee).to_a
  end

  def scope(state)
    base.where(CONDITIONS.fetch(state))
  end

  def base
    @account.conversations
            .joins("INNER JOIN (#{replies.to_sql}) audit_replies ON audit_replies.conversation_id = conversations.id")
            .joins("LEFT JOIN (#{latest_reviews.to_sql}) audit_latest ON audit_latest.subject_id = conversations.id")
  end

  def replies
    Message.unscoped.where(account_id: @account.id, message_type: :outgoing, private: false, sender_type: %w[User AgentBot],
                           created_at: range)
           .group(:conversation_id).select('messages.conversation_id, MAX(messages.created_at) AS last_reply_at')
  end

  def latest_reviews
    CrmAiAuditReview.where(account_id: @account.id, subject_type: Conversation.name, report_date: @since..)
                    .where('COALESCE(crm_ai_audit_reviews.since, crm_ai_audit_reviews.report_date) <= ?', @until_date)
                    .select('DISTINCT ON (crm_ai_audit_reviews.subject_id) crm_ai_audit_reviews.subject_id, ' \
                            'crm_ai_audit_reviews.id AS review_id, crm_ai_audit_reviews.report_date, ' \
                            'crm_ai_audit_reviews.reaudit_requested_at, crm_ai_audit_reviews.status')
                    .order(Arel.sql('crm_ai_audit_reviews.subject_id, crm_ai_audit_reviews.report_date DESC, crm_ai_audit_reviews.id DESC'))
  end

  def row(conversation, review)
    { id: conversation.id, display_id: conversation.display_id, contact_name: conversation.contact&.name,
      inbox_name: conversation.inbox&.name, assignee_name: conversation.assignee&.available_name,
      last_reply_at: conversation.audit_last_reply_at, state: state_of(review), audit: review && review_payload(review) }
  end

  def state_of(review)
    return 'none' if review.nil?
    return 'marked' if review.reaudit_requested_at

    review.settled? ? 'audited' : 'none'
  end

  def review_payload(review)
    { id: review.id, date: review.report_date.iso8601, status: review.status, score: review.score&.to_f,
      handled_by: review.handled_by, summary: review.summary, improvement: review.improvement,
      marked_at: review.reaudit_requested_at }
  end
end
