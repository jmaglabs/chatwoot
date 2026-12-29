# What the AI says is left to do in a conversation (Atendimento > Pendências,
# see Crm::Ai::PendingAnalysis). Conversations are addressed by display id.
#   GET  /crm/conversation_analyses/:id           the result of one conversation (anyone who sees it)
#   POST /crm/conversation_analyses/:id/analyze   analyses that one now, waits for the answer (409 already_reading: it is being read,
#                                                 a second click must not pay for it twice; 422 still_open: neither
#                                                 resolved nor snoozed)
#   POST /crm/conversation_analyses/:id/settle    "Marcar como feito" (settled: false takes it back), for who may take the conversation
#   GET  /crm/conversation_analyses/choices       the AI choices and the inboxes
#   GET  /crm/conversation_analyses/estimate      how many and what it costs, per AI choice
#   POST /crm/conversation_analyses/analyze_many  queues them (one run at a time per account)
#   GET  /crm/conversation_analyses/progress      the running run, else the last one of the day
#   POST /crm/conversation_analyses/cancel        cancels the running run
# Which ones (estimate and analyze_many): ids[] (display ids), or inbox_ids[],
# period (7, 30, 90, all, or custom with from and to; or since/until, YYYY-MM-DD:
# the last activity), max (at most that many, the newest first), statuses[] (resolved,
# snoozed) and again (also those already analysed with nothing new since).
# Everything but the result of one conversation and settle is for administrators only.
# Nothing is sent to the customer and the conversation is never changed.
class Api::V1::Accounts::Crm::ConversationAnalysesController < Api::V1::Accounts::Crm::BaseController
  DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/

  requires_account_module :ai_agents

  before_action :fetch_conversation, only: [:show, :analyze, :settle]
  before_action -> { authorize CrmAiSetting, :update? }, except: [:show, :settle]

  def show
    render json: analysis_payload(@conversation)
  end

  def analyze
    return render_error('still_open') unless closed?
    return render_error(blocked_reason) if blocked_reason

    choice = Crm::Ai::PendingAnalysisTargets.choice(Current.account, provider: params[:provider], model: params[:model])
    return render_error('no_model') if choice.nil?

    result = Crm::Ai::PendingAnalysis.once(@conversation) do
      Crm::Ai::PendingAnalysis.new(@conversation, provider: choice, user: current_user).perform
    end
    return render json: { error: 'already_reading' }, status: :conflict unless result
    return render_error(result.problem) if result.blocked?

    render json: analysis_payload(@conversation)
  end

  def settle
    authorize @conversation, :take?, policy_class: CrmAttendancePolicy
    row = shown_analysis
    return render_error('no_analysis') if row&.situation.nil?

    row.settle!(ActiveModel::Type::Boolean.new.cast(params.fetch(:settled, true)) ? current_user : nil)
    render json: analysis_payload(@conversation)
  end

  def choices
    render json: { models: Crm::Ai::PendingAnalysisTargets.model_options(Current.account),
                   inboxes: Current.account.inboxes.order(:name).map { |inbox| { id: inbox.id, name: inbox.name } },
                   statuses: Crm::Ai::PendingAnalysisTargets::STATUSES, limit: Crm::Ai::PendingAnalysisTargets::MAX_PER_RUN,
                   blocked_reason: blocked_reason, run: Crm::Ai::PendingAnalysisRun.payload(Crm::Ai::PendingAnalysisRun.latest(Current.account)) }
  end

  def estimate
    targets = load_targets
    return if targets.nil?

    render json: { count: targets.count, queued: targets.ids.size, limit: targets.limit,
                   options: targets.estimate(Crm::Ai::PendingAnalysisTargets.model_options(Current.account)),
                   remaining_cents: Crm::Ai::Budget.new(Current.account).remaining_cents&.to_f,
                   blocked_reason: blocked_reason, running: Crm::Ai::PendingAnalysisRun.busy?(Current.account) }
  end

  def analyze_many
    return render json: { error: 'running' }, status: :conflict if Crm::Ai::PendingAnalysisRun.busy?(Current.account)

    targets = load_targets
    return if targets.nil?

    choice = Crm::Ai::PendingAnalysisTargets.choice(Current.account, provider: params[:provider], model: params[:model])
    error = start_error(targets, choice)
    return render_error(error) if error

    # nil when another click started a run at the same time.
    run = Crm::Ai::PendingAnalysisRun.start!(Current.account, targets.ids, choice: choice, user: current_user)
    return render json: { error: 'running' }, status: :conflict if run.nil?

    render json: { queued: targets.ids.size, run: Crm::Ai::PendingAnalysisRun.payload(run) }
  end

  def progress
    render json: { run: Crm::Ai::PendingAnalysisRun.payload(Crm::Ai::PendingAnalysisRun.latest(Current.account)) }
  end

  def cancel
    run = Crm::Ai::PendingAnalysisRun.current(Current.account)
    Crm::Ai::PendingAnalysisRun.cancel!(run) if run
    render json: { run: Crm::Ai::PendingAnalysisRun.payload(run&.reload) }
  end

  private

  def attendance
    @attendance ||= Crm::Attendance.new(account: Current.account, user: current_user, administrator: Current.account_user.administrator?)
  end

  def fetch_conversation
    @conversation = attendance.visible.find_by!(display_id: params[:id])
  end

  def closed?
    CrmAiConversationAnalysis.closed?(@conversation)
  end

  # nil while the attendance goes on, or when the reading was made before it ended.
  def shown_analysis
    row = CrmAiConversationAnalysis.find_by(conversation_id: @conversation.id) if closed?
    row unless row&.outdated?
  end

  # after_close: an administrator learns that the AI reads it when the attendance ends.
  def analysis_payload(conversation)
    row = shown_analysis
    newest = CrmAiConversationAnalysis.newest_message_ids([conversation.id])[conversation.id]
    admin = Current.account_user.administrator?
    { analysis: row&.summary(newest), can_analyze: admin && closed?, after_close: admin && !closed?,
      can_settle: CrmAttendancePolicy.new(pundit_user, conversation).take?, queued: row&.queued_run_id.present? }
  end

  def load_targets
    dates = params[:ids].present? ? {} : dates_param
    return render_error('invalid_period') && nil if dates.nil?

    Crm::Ai::PendingAnalysisTargets.new(Current.account, ids: (id_list_param(:ids) if params[:ids].present?), inbox_ids: id_list_param(:inbox_ids),
                                                         statuses: statuses_param, again: again_param, limit: params[:max], **dates)
  end

  # The period asked for ({}: any time); nil when it is not valid.
  def dates_param
    return days_param if params[:period].blank?

    range = Crm::Ai::SelfLearningTargets.range_for(params[:period], Current.account, from: params[:from], to: params[:to])
    range && { period: range }
  end

  def days_param
    since = parse_day(params[:since])
    until_date = parse_day(params[:until])
    { since: since, until_date: until_date } unless since == false || until_date == false || (since && until_date && since > until_date)
  end

  def statuses_param
    Array(params[:statuses]).map(&:to_s).presence || Crm::Ai::PendingAnalysisTargets::STATUSES
  end

  def again_param
    ActiveModel::Type::Boolean.new.cast(params[:again]) || false
  end

  # nil when blank, false when invalid.
  def parse_day(value)
    return if value.blank?
    return false unless DATE_FORMAT.match?(value.to_s)

    Date.iso8601(value.to_s)
  rescue Date::Error
    false
  end

  def start_error(targets, choice)
    return 'nothing_to_analyze' if targets.ids.empty?
    return blocked_reason if blocked_reason

    'no_model' if choice.nil?
  end

  def blocked_reason
    return @blocked_reason if defined?(@blocked_reason)

    @blocked_reason = Crm::AiTeam.blocked_reason(Current.account)&.to_s
  end

  def render_error(code)
    render json: { error: code.to_s }, status: :unprocessable_entity
  end
end
