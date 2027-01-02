# Equipe de IA: the agents of the account. index for everyone in the Chat (the
# Central shows only the ones the person may ask) and, in the other systems, for
# who manages the AI; update for administrators and the
# roles with ai_agent_manage (on/off, autonomy, limits, business hours,
# Instruções personalizadas). The agents only administrators may ask (Agente
# geral, Curador e Auditor) are changed only by them.
#
# The Auditor is the daily audit: its switch is the one of the audit
# (CrmAiAuditSetting), and only administrators change it, as the audit.
# The Curador de conhecimento is "Aprender com as conversas": its switch and
# learning_schedule, learning_daily_limit and learning_confirm_cents are saved
# in CrmAiSetting (self_learning_*), by administrators. Its autonomy says what
# happens to what it learns: 'suggest' waits for approval, 'auto' saves alone
# (Crm::Ai::KnowledgeAutoSave). The two are one card,
# the Curador e Auditor, with one limit of conversations for everything it reads
# (learning_daily_limit, see Crm::Ai::DailyLimit). An empty one (null or "")
# means all the conversations.
# A change of the Instruções personalizadas is logged in the Registro de
# atividades with the saved text (its version).
class Api::V1::Accounts::Crm::AiTeamAgentsController < Api::V1::Accounts::Crm::BaseController
  include CrmAiTeamJson

  # The Equipe de IA belongs to every system: who is not in the Chat only reaches the agents that work
  # for all of them (Crm::AiTeam::Catalog.within_reach?).
  account_system :any
  requires_account_module :ai_agents

  def index
    authorize CrmAiTeamAgent, :team?
    agents = CrmAiTeamAgent.all_for(Current.account).select { |agent| within_reach?(agent.kind) }
    render json: { payload: agents.map { |agent| ai_team_agent_json(agent, Current.account_user) },
                   ai_ready: Crm::AiTeam.provider_for(Current.account).present? }
  end

  def update
    authorize CrmAiTeamAgent, :update?
    return head :not_found unless CrmAiTeamAgent::KINDS.include?(params[:id])
    raise Pundit::NotAuthorizedError unless within_reach?(params[:id])

    agent = CrmAiTeamAgent.for(Current.account, params[:id])
    # The agents only administrators ask are also changed only by them.
    authorize CrmAiSetting, :update? if Crm::AiTeam::Catalog.permission_label(agent.kind) == 'administrator'
    return render_error(I18n.t('crm_ai_team.errors.no_instructions')) if instructions_refused?(agent)

    save(agent)
  end

  private

  def within_reach?(kind)
    Crm::AiTeam::Catalog.within_reach?(Current.account_user, kind)
  end

  def save(agent)
    previous = agent.custom_instructions.to_s
    agent.assign_attributes(agent_params)
    info = Crm::AiTeam::Catalog.info(agent.kind)
    agent.autonomy = 'suggest' unless info[:acts] || info[:learns]
    return render_error(agent.errors.full_messages.to_sentence) unless save_agent(agent)

    log_instructions(agent, previous) if agent.custom_instructions != previous
    render json: ai_team_agent_json(agent, Current.account_user)
  end

  # The Auditor's switch is the switch of the daily audit (the column follows it);
  # the Curador's is the one of "Aprender com as conversas", with its settings.
  def save_agent(agent)
    CrmAiTeamAgent.transaction do
      agent.save!
      CrmAiAuditSetting.for!(Current.account).update!(enabled: agent.enabled) if agent.auditor? && agent_params.key?(:enabled)
      save_learning(agent) if agent.curator?
    end
    true
  rescue ActiveRecord::RecordInvalid => e
    e.record.errors.each { |error| agent.errors.add(:base, error.message) } unless e.record == agent
    false
  end

  def save_learning(agent)
    settings = CrmAiSetting.for(Current.account)
    settings.self_learning_enabled = agent.enabled if agent_params.key?(:enabled)
    learning_params.each { |name, value| settings[name] = value }
    settings.save! if settings.changed? || settings.new_record?
  end

  LEARNING_PARAMS = { learning_schedule: :self_learning_schedule, learning_daily_limit: :self_learning_daily_limit,
                      learning_confirm_cents: :self_learning_confirm_cents }.freeze

  # Only the fields sent; a sent learning_daily_limit may be empty (all the conversations).
  def learning_params
    LEARNING_PARAMS.filter_map do |param, column|
      next unless params.key?(param)

      value = params[param].presence
      [column, value] if value || param == :learning_daily_limit
    end.to_h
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
