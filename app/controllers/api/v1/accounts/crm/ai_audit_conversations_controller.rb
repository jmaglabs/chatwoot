# Auditoria da IA > Conversas (see Crm::Ai::AuditConversations): the
# conversations answered from a day on, with their audit, and the audit by
# hand of the ones without one. Administrators only. since=YYYY-MM-DD is
# required; until=YYYY-MM-DD is today (account time zone) when left out; at
# most 366 days.
#   GET  /crm/ai_audit_conversations           ?since&until&state=none|marked|audited|all&page=1
#   GET  /crm/ai_audit_conversations/estimate  ?since&until&ids[]= (without ids: every one without an audit)
#   POST /crm/ai_audit_conversations/audit     { since, until, ids: [] } or { since, until, all: true }
#   POST /crm/ai_audit_conversations/mark      { since, until, ids: [], marked: true|false }
# The audit runs in the background, at most 200 conversations at a time, one
# run at a time per account, within the monthly limit of the AI.
class Api::V1::Accounts::Crm::AiAuditConversationsController < Api::V1::Accounts::Crm::BaseController
  DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/

  requires_account_module :ai_agents

  before_action -> { authorize CrmAiSetting, %w[audit mark].include?(action_name) ? :update? : :show? }
  before_action :load_period

  def index
    render json: @period.page(params[:state].to_s, params[:page])
  end

  def estimate
    render json: estimate_payload(@period.targets(selected_ids))
  end

  def audit
    return render json: { error: 'running' }, status: :conflict if running?

    targets = @period.targets(selected_ids)
    error = audit_error(targets)
    return render json: { error: error }, status: :unprocessable_entity if error

    run = CrmAiBackgroundRun.create!(account: Current.account, kind: Crm::Ai::AuditConversations::RUN_KIND, status: 'running',
                                     started_at: Time.current)
    Crm::Ai::AuditConversationsJob.perform_later(Current.account.id, run.id, targets.map { |id, day| [id, day.iso8601] })
    render json: { queued: targets.size, run_id: run.id }
  end

  def mark
    marked = ActiveModel::Type::Boolean.new.cast(params.fetch(:marked, true))
    render json: { marked: @period.mark(id_list_param(:ids), marked: marked) }
  end

  private

  def load_period
    since = parse_day(params[:since])
    until_date = params[:until].present? ? parse_day(params[:until]) : today
    return render_period_error if since.nil? || until_date.nil? || since > until_date
    return render_period_error if (until_date - since).to_i >= Crm::Ai::AuditConversations::MAX_DAYS

    @period = Crm::Ai::AuditConversations.new(Current.account, since: since, until_date: until_date)
  end

  def render_period_error
    render json: { error: 'invalid_period' }, status: :unprocessable_entity
  end

  def parse_day(value)
    DATE_FORMAT.match?(value.to_s) ? Date.iso8601(value.to_s) : nil
  rescue Date::Error
    nil
  end

  def today
    Time.current.in_time_zone(Crm::Ai::Budget.timezone_for(Current.account)).to_date
  end

  # nil: every conversation without an audit.
  def selected_ids
    ActiveModel::Type::Boolean.new.cast(params[:all]) ? nil : id_list_param(:ids)
  end

  def running?
    CrmAiBackgroundRun.where(account_id: Current.account.id, kind: Crm::Ai::AuditConversations::RUN_KIND, status: 'running')
                      .exists?(started_at: CrmAiBackgroundRun::STALE_AFTER.ago..)
  end

  def criteria_count
    @criteria_count ||= CrmAiAuditCriterion.where(account_id: Current.account.id).active.count
  end

  def blocked_reason
    return @blocked_reason if defined?(@blocked_reason)

    @blocked_reason = Crm::Ai::Client.account_blocked_reason(Current.account)&.to_s
  end

  def audit_error(targets)
    return 'nothing_to_audit' if targets.empty?
    return 'no_criteria' if criteria_count.zero?

    blocked_reason
  end

  # Saved without a score and without an AI call: the customer never wrote.
  def no_customer_count(targets)
    Crm::Ai::CustomerSpeech.without(Current.account.conversations.where(id: targets.map(&:first))).count
  end

  def remaining_cents
    Crm::Ai::Budget.new(Current.account).remaining_cents&.to_f
  end

  def estimate_payload(targets)
    setting = CrmAiAuditSetting.for!(Current.account)
    per_review = Crm::Ai::AuditEstimate.new(Current.account, setting).per_review_cents
    no_customer = no_customer_count(targets)
    { count: targets.size, pending: selected_ids.nil? ? @period.pending_count : targets.size,
      limit: Crm::Ai::AuditConversations::MAX_PER_RUN, per_review_cents: per_review.round(4),
      no_customer: no_customer, total_cents: (per_review * (targets.size - no_customer)).round(4), remaining_cents: remaining_cents,
      criteria: criteria_count, blocked_reason: blocked_reason, running: running? }
  end
end
