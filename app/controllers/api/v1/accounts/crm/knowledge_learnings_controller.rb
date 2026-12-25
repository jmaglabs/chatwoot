# "Analisar conversas recentes" on the card of the Curador de conhecimento
# (Equipe de IA): how many conversations a reading would take and its cost,
# and the reading itself. Administrators only.
#   GET  /crm/knowledge_learning   ?period=7|30|90|365|all&inbox_id=
#   POST /crm/knowledge_learning   { period, inbox_id, confirmed }
# A reading above the amount the account chose, or above what is left of the
# monthly limit, needs confirmed: true. One reading at a time per account; it
# runs in the background (Crm::Ai::SelfLearningRequestJob) and only creates
# suggestions for an administrator.
class Api::V1::Accounts::Crm::KnowledgeLearningsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents

  before_action -> { authorize CrmAiSetting, action_name == 'create' ? :update? : :show? }
  before_action :load_targets

  def show
    render json: payload
  end

  def create
    error = start_error
    return render json: payload.merge(error: error), status: error == 'running' ? :conflict : :unprocessable_content if error

    run = Crm::Ai::SelfLearningRequest.start!(Current.account, @targets.ids, user: current_user)
    log(run)
    render json: payload.merge(queued: @targets.ids.size, run_id: run.id)
  rescue Crm::Ai::SelfLearningRequest::Busy
    render json: payload.merge(error: 'running'), status: :conflict
  end

  private

  def load_targets
    inbox_id = params[:inbox_id].presence
    return render json: { error: 'inbox_not_found' }, status: :unprocessable_content if inbox_id && !Current.account.inboxes.exists?(id: inbox_id)

    period = Crm::Ai::SelfLearningTargets::PERIODS.include?(params[:period].to_s) ? params[:period].to_s : '7'
    @targets = Crm::Ai::SelfLearningTargets.new(Current.account, range: Crm::Ai::SelfLearningTargets.range_for(period, Current.account),
                                                                 inbox_id: inbox_id)
  end

  def payload
    @payload ||= Crm::Ai::SelfLearningEstimate.new(Current.account).payload(@targets.ids.size).merge(
      available: @targets.count, limit: Crm::Ai::SelfLearningTargets::MAX_PER_RUN, enabled: settings.self_learning_enabled?,
      running: Crm::Ai::SelfLearningRequest.running?(Current.account), blocked_reason: blocked_reason,
      queue_full: CrmKnowledgeSuggestion.queue_full?(Current.account),
      last_run: Crm::Ai::SelfLearningRequest.run_json(Crm::Ai::SelfLearningRequest.latest(Current.account))
    )
  end

  def start_error
    return 'off' unless settings.self_learning_enabled?
    return 'running' if payload[:running]
    return 'nothing_new' if @targets.ids.empty?
    return 'queue_full' if payload[:queue_full]

    blocked_reason || ('confirmation_required' if unconfirmed?)
  end

  def unconfirmed?
    payload[:needs_confirmation] && !ActiveModel::Type::Boolean.new.cast(params[:confirmed])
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
                              user: current_user, summary: I18n.t('crm_ai_team.curator.activity.started', count: @targets.ids.size),
                              payload: { run_id: run.id, count: @targets.ids.size, total_cents: payload[:total_cents] })
  end
end
