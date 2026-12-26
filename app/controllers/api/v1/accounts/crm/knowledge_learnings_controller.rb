# "Analisar período" of the Curador, Auditor e Treinador (Equipe de IA): how many conversations a reading would take and its cost, and the
# reading itself. Administrators only.
#   GET  /crm/knowledge_learning   ?period=7|30|90|all|custom&from=&to=&inbox_ids[]=&only=&max=
#   POST /crm/knowledge_learning   { period, from, to, inbox_ids, only, max, confirmed, confirmed_cents }
#   DELETE /crm/knowledge_learning  cancels the reading going on; what it read stays
# from and to (YYYY-MM-DD, both included) go with custom; inbox_ids blank: every
# inbox (inbox_id, one inbox, is still accepted); only: learn or evaluate (blank: both,
# each conversation read once); max reads at most that
# many, the newest first (blank: all of them; not sent: the one limit saved on
# the card, CrmAiSetting#learning_daily_limit). A reading always needs confirmed: true, after the
# person saw the cost; confirmed_cents is the cost they saw: when it went up
# meanwhile, the screen shows the new one and asks again. One reading at a time
# per account; it runs in the background (Crm::Ai::DailyReadingJob) and only
# creates suggestions for an administrator. no_customer: how many, with the audit on, get no
# rating because the customer never wrote (with only=evaluate they are left out).
# pending: true also finds what is left to do in the conversations, in the same call
# (Crm::Ai::ReadingPlan), with statuses[], again, provider and model as in
# /crm/conversation_analyses: one limit, one cost and one start for all of it.
class Api::V1::Accounts::Crm::KnowledgeLearningsController < Api::V1::Accounts::Crm::BaseController
  # Blank (all of the period) or a whole number from 1.
  MAX_FORMAT = /\A([1-9]\d{0,6})?\z/

  requires_account_module :ai_agents

  before_action -> { authorize CrmAiSetting, action_name == 'show' ? :show? : :update? }
  before_action :load_targets, except: [:destroy]

  def show
    render json: payload
  end

  def create
    error = start_error
    return render json: payload.merge(error: error), status: error == 'running' ? :conflict : :unprocessable_content if error

    run = start_run
    log(run)
    render json: payload.merge(queued: count, run_id: run.id)
  rescue Crm::Ai::SelfLearningRequest::Busy
    render json: payload.merge(error: 'running'), status: :conflict
  end

  def destroy
    Crm::Ai::SelfLearningRequest.cancel!(Current.account)
    render json: { last_run: last_run }
  end

  private

  def load_targets
    error = params_error
    return render json: { error: error }, status: :unprocessable_content if error

    @targets = Crm::Ai::SelfLearningRequest.targets(Current.account, only: only, range: range, inbox_id: inbox_ids, limit: limit)
    @plan = plan if finds_pending?
    @targets = @plan.reading if @plan
  end

  def plan
    choice = Crm::Ai::PendingAnalysisTargets.choice(Current.account, provider: params[:provider], model: params[:model])
    statuses = Array(params[:statuses]).map(&:to_s)
    pending = Crm::Ai::PendingAnalysisTargets.new(Current.account, inbox_ids: inbox_ids, period: range, statuses: statuses,
                                                                   again: ActiveModel::Type::Boolean.new.cast(params[:again]))
    Crm::Ai::ReadingPlan.new(Current.account, reading: @targets, pending: pending, choice: choice, only: only, limit: limit)
  end

  def finds_pending?
    ActiveModel::Type::Boolean.new.cast(params[:pending])
  end

  def start_run
    return @plan.start!(user: current_user) if @plan

    Crm::Ai::SelfLearningRequest.start!(Current.account, @targets, user: current_user, only: only)
  end

  def count
    @plan ? @plan.count : @targets.size
  end

  def limit
    params.key?(:max) ? params[:max].presence&.to_i : settings.learning_daily_limit
  end

  def inbox_ids
    @inbox_ids ||= Array(params[:inbox_ids].presence || params[:inbox_id].presence).compact_blank.map(&:to_i).uniq
  end

  def only
    params[:only].presence&.to_s
  end

  def params_error
    return 'inbox_not_found' if Current.account.inboxes.where(id: inbox_ids).count != inbox_ids.size
    return 'invalid_part' if only && Crm::Ai::SelfLearningRequest::PARTS.exclude?(only)
    return 'invalid_max' unless params[:max].to_s.match?(MAX_FORMAT)

    'invalid_period' if range.nil?
  end

  def range
    return @range if defined?(@range)

    period = params[:period].presence || Crm::Ai::SelfLearningTargets::DEFAULT_PERIOD
    @range = Crm::Ai::SelfLearningTargets.range_for(period, Current.account, from: params[:from], to: params[:to])
  end

  def payload
    @payload ||= estimate.merge(
      available: @plan ? @plan.available : @targets.count, no_customer: estimate[:audits] ? @targets.no_customer : 0,
      enabled: settings.self_learning_enabled?, audit_enabled: audit_enabled?,
      running: Crm::Ai::SelfLearningRequest.running?(Current.account), blocked_reason: blocked_reason, last_run: last_run, pending: pending_payload
    )
  end

  # Of what is left to do: how many conversations, how many need a call of their own,
  # the AI choices and whether an analysis of it is going on.
  def pending_payload
    return if @plan.nil?

    { count: @plan.pending_ids.size, apart: @plan.apart.size, options: Crm::Ai::PendingAnalysisTargets.model_options(Current.account),
      running: Crm::Ai::PendingAnalysisRun.current(Current.account).present? }
  end

  def last_run
    Crm::Ai::SelfLearningRequest.run_json(Crm::Ai::SelfLearningRequest.latest(Current.account))
  end

  def estimate
    @estimate ||= @plan&.estimate ||
                  Crm::Ai::SelfLearningEstimate.new(Current.account, only: only, sample: @targets.sample).payload(@targets.size)
  end

  def start_error
    return only == Crm::Ai::SelfLearningRequest::EVALUATE ? 'audit_off' : 'off' unless part_on?
    return 'running' if busy?
    return 'nothing_new' if count.zero?

    ai_error || ('confirmation_required' unless confirmed?)
  end

  def busy?
    payload[:running] || payload.dig(:pending, :running)
  end

  def ai_error
    blocked_reason || ('no_model' if @plan && @plan.choice.nil?)
  end

  def part_on?
    only == Crm::Ai::SelfLearningRequest::EVALUATE ? audit_enabled? : settings.self_learning_enabled?
  end

  def audit_enabled?
    return @audit_enabled if defined?(@audit_enabled)

    @audit_enabled = Crm::Ai::AuditPart.new(Current.account).on?
  end

  def confirmed?
    return false unless ActiveModel::Type::Boolean.new.cast(params[:confirmed])

    params[:confirmed_cents].blank? || payload[:total_cents] <= params[:confirmed_cents].to_f + 0.01
  end

  def settings
    @settings ||= CrmAiSetting.for(Current.account)
  end

  def blocked_reason
    return @blocked_reason if defined?(@blocked_reason)

    @blocked_reason = Crm::Ai::Client.account_blocked_reason(Current.account)&.to_s
  end

  # Registro de atividades da Equipe de IA: who asked for the reading.
  def log(run)
    CrmAiTeamActivity.create!(account: Current.account, agent_kind: CrmAiTeamAgent::CURATOR, kind: 'action', status: 'done',
                              user: current_user, summary: I18n.t('crm_ai_team.curator.activity.started', count: count),
                              payload: { run_id: run.id, count: count, total_cents: payload[:total_cents] })
  end
end
