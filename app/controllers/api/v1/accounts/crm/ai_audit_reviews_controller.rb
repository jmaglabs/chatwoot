# The ratings of the daily audit, each one with an address of its own (see Crm::Ai::AuditReviews).
#   GET /crm/ai_audit_reviews      ?since=YYYY-MM-DD&until=YYYY-MM-DD (today when left out; at most 366 days)
#                                  &channel=conversation|call &handled_by=human|ai &handler_id=
#                                  &score=rated|low|unrated &page=1
#   GET /crm/ai_audit_reviews      ?conversation_id=123 (display id) &score= &page=1: of one conversation and its
#                                  calls, any day
#   GET /crm/ai_audit_reviews/:id
# Administrators see all of them. An attendant sees only their own, and only when the administrator
# shares them ("Cada atendente vê o próprio resumo").
class Api::V1::Accounts::Crm::AiAuditReviewsController < Api::V1::Accounts::Crm::BaseController
  DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/
  NUMBER = /\A\d{1,18}\z/

  requires_account_module :ai_agents

  before_action :authorize_reviews

  def index
    return render json: conversation_page if number(:conversation_id)

    since = parse_day(params[:since])
    until_date = params[:until].present? ? parse_day(params[:until]) : today
    return render json: { error: 'invalid_period' }, status: :unprocessable_entity unless valid_period?(since, until_date)

    page = reviews.page({ since: since, until_date: until_date, **choices }, number(:page))
    # The choices of "Quem atendeu". An attendant sees only their own ratings, so has none.
    page[:meta][:authors] = administrator? ? ActivityLog::Authors.of(Current.account) : nil
    render json: page
  end

  def show
    review = reviews.find(number(:id))
    raise ActiveRecord::RecordNotFound if review.nil?

    render json: review
  end

  private

  def conversation_page
    reviews.page({ conversation: number(:conversation_id), **choices }, number(:page))
  end

  def choices
    { channel: params[:channel].to_s, handled_by: params[:handled_by].to_s, handler_id: number(:handler_id),
      score: params[:score].to_s }
  end

  # An id or a page; nil when it is not one.
  def number(key)
    NUMBER.match?(params[key].to_s) ? params[key].to_s.to_i : nil
  end

  def reviews
    Crm::Ai::AuditReviews.new(Current.account, agent_id: administrator? ? nil : Current.user.id)
  end

  def administrator?
    Current.account_user&.administrator?
  end

  def authorize_reviews
    return if Current.account_user.present? && !administrator? && CrmAiAuditSetting.for(Current.account).share_with_agents?

    authorize CrmAiSetting, :show?
  end

  def valid_period?(since, until_date)
    since && until_date && since <= until_date && (until_date - since).to_i < Crm::Ai::AuditConversations::MAX_DAYS
  end

  def parse_day(value)
    DATE_FORMAT.match?(value.to_s) ? Date.iso8601(value.to_s) : nil
  rescue Date::Error
    nil
  end

  def today
    Time.current.in_time_zone(Crm::Ai::Budget.timezone_for(Current.account)).to_date
  end
end
