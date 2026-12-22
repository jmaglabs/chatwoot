# Equipe de IA: the agents of the account. index for everyone (the Central
# shows only the ones the person may ask); update for administrators (on/off,
# autonomy, limits, business hours, Instruções personalizadas).
#
# The Auditor is the daily audit: its switch is the one of the audit
# (CrmAiAuditSetting), and only administrators change it, as the audit.
# A change of the Instruções personalizadas is logged in the Registro de
# atividades with the saved text (its version).
class Api::V1::Accounts::Crm::AiTeamAgentsController < Api::V1::Accounts::Crm::BaseController
  include CrmAiTeamJson
  requires_account_module :ai_agents

  def index
    authorize CrmAiTeamAgent, :index?
    agents = CrmAiTeamAgent.all_for(Current.account)
    render json: { payload: agents.map { |agent| ai_team_agent_json(agent, Current.account_user) },
                   ai_ready: Crm::AiTeam.provider_for(Current.account).present? }
  end

  def update
    authorize CrmAiTeamAgent, :update?
    return head :not_found unless CrmAiTeamAgent::KINDS.include?(params[:id])

    agent = CrmAiTeamAgent.for(Current.account, params[:id])
    authorize CrmAiSetting, :update? if agent.auditor?
    return render_error(I18n.t('crm_ai_team.errors.no_instructions')) if instructions_refused?(agent)

    save(agent)
  end

  private

  def save(agent)
    previous = agent.custom_instructions.to_s
    agent.assign_attributes(agent_params)
    agent.autonomy = 'suggest' unless Crm::AiTeam::Catalog.info(agent.kind)[:acts]
    return render_error(agent.errors.full_messages.to_sentence) unless save_agent(agent)

    log_instructions(agent, previous) if agent.custom_instructions != previous
    render json: ai_team_agent_json(agent, Current.account_user)
  end

  # The Auditor's switch is the switch of the daily audit (the column follows it).
  def save_agent(agent)
    CrmAiTeamAgent.transaction do
      agent.save!
      CrmAiAuditSetting.for!(Current.account).update!(enabled: agent.enabled) if agent.auditor? && agent_params.key?(:enabled)
    end
    true
  rescue ActiveRecord::RecordInvalid
    false
  end

  def instructions_refused?(agent)
    params.key?(:custom_instructions) && !Crm::AiTeam::Catalog.instructions?(agent.kind)
  end

  def log_instructions(agent, previous)
    reset = agent.custom_instructions.blank?
    CrmAiTeamActivity.create!(
      account: Current.account, agent_kind: agent.kind, kind: 'settings', status: 'done', user: Current.user,
      summary: I18n.t("crm_ai_team.instructions.#{reset ? 'reset' : 'saved'}"),
      payload: { instructions: agent.custom_instructions, previous_length: previous.length }
    )
  end

  def render_error(message)
    render json: { message: message }, status: :unprocessable_content
  end

  def agent_params
    params.permit(:enabled, :autonomy, :daily_limit, :monthly_limit, :business_hours_only, :custom_instructions)
  end
end
