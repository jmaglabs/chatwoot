# Agente de IA > Auditoria da IA (see Crm::Ai::DailyAudit). Administrators only,
# except my_summary.
#   GET   /crm/ai_audit             settings, criteria, cost estimate and the last run
#   PATCH /crm/ai_audit             { crm_ai_audit: { enabled, inbox_ids, conversation_statuses, audience,
#                                     run_at, include_calls, share_with_agents } } (the limit of
#                                     conversations is the one of the Curador e Auditor)
#   GET   /crm/ai_audit/report      ?date=YYYY-MM-DD (else the latest day with reviews)
#   GET   /crm/ai_audit/evolution   ?days=7|30|90 (30 by default)
#   GET   /crm/ai_audit/my_summary  the attendant's own reviews, only when the
#                                   administrator shares them ({ shared: false } otherwise);
#                                   ?check=1 answers only { shared } (the menu uses it)
class Api::V1::Accounts::Crm::AiAuditsController < Api::V1::Accounts::Crm::BaseController
  DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/

  SETTINGS = %i[enabled inbox_ids conversation_statuses audience run_at include_calls share_with_agents last_run_on].freeze

  requires_account_module :ai_agents

  before_action :authorize_audit, except: [:my_summary]

  def show
    render json: settings_payload(CrmAiAuditSetting.for!(Current.account))
  end

  def update
    setting = CrmAiAuditSetting.for!(Current.account)
    setting.update!(setting_params)
    render json: settings_payload(setting)
  end

  def report
    render json: Crm::Ai::AuditReport.new(Current.account, date: report_date).payload
  end

  def evolution
    render json: { days: Crm::Ai::AuditReport.evolution(Current.account, days: params[:days]) }
  end

  def my_summary
    return render json: { shared: false } unless CrmAiAuditSetting.for(Current.account).share_with_agents?
    return render json: { shared: true } if params[:check].present?

    payload = Crm::Ai::AuditReport.new(Current.account, date: report_date(agent_id: Current.user.id), agent_id: Current.user.id).payload
    render json: payload.except(:low).merge(shared: true)
  end

  private

  def authorize_audit
    authorize CrmAiSetting, action_name == 'update' ? :update? : :show?
  end

  def setting_params
    params.require(:crm_ai_audit).permit(:enabled, :audience, :run_at, :include_calls, :share_with_agents,
                                         inbox_ids: [], conversation_statuses: [])
  end

  def report_date(agent_id: nil)
    value = params[:date].to_s
    return Date.iso8601(value) if DATE_FORMAT.match?(value)

    scope = CrmAiAuditReview.where(account_id: Current.account.id)
    scope = scope.where(agent_id: agent_id, handled_by: 'human') if agent_id
    scope.maximum(:report_date) || (local_now.to_date - 1)
  rescue Date::Error
    local_now.to_date - 1
  end

  def local_now
    Time.current.in_time_zone(Crm::Ai::Budget.timezone_for(Current.account))
  end

  def settings_payload(setting)
    { setting: setting.slice(*SETTINGS),
      criteria: CrmAiAuditCriterion.where(account_id: Current.account.id).ordered.map(&:payload),
      estimate: Crm::Ai::AuditEstimate.new(Current.account, setting).payload,
      timezone: Crm::Ai::Budget.timezone_for(Current.account),
      blocked_reason: Crm::AiTeam.blocked_reason(Current.account)&.to_s,
      last_run: last_run }
  end

  def last_run
    run = CrmAiBackgroundRun.where(account_id: Current.account.id, kind: Crm::Ai::DailyAudit::FEATURE).recent_first.first
    run && { status: run.display_status, started_at: run.started_at, items_processed: run.rated_count,
             skip_reason: run.skip_reason, error_code: run.error_code, stopped: run.stopped_code }
  end
end
