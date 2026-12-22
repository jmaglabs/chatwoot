# What approving a proposal of the Criador de agentes does (Crm::AiTeam::Decision):
#   create: creates the AI agent turned off and without inboxes, with the
#           proposed configuration as its first version;
#   adjust: saves the changes in the draft of the agent, only while nobody
#           changed the agent since the proposal (the version that answers
#           customers stays until a person publishes the draft).
# The person who approves needs the permission of the Agentes de IA. When the
# proposal cannot run any more (the agent changed or is gone, a field is not
# valid now) it raises Crm::AiTeam::Decision::Failed and the proposal waits.
# The result carries the notice and the link the screens show.
module Crm::AiTeam::Builder::Approval
  module_function

  def run(activity, user)
    payload = activity.payload.to_h
    payload['action'] == 'adjust' ? adjust(activity.account, payload, user) : create(activity.account, payload, user)
  end

  def create(account, payload, user)
    allowed!(account, user)
    max = Crm::AiTeam::Agents::Builder::MAX_AGENTS
    fail!('too_many', count: max) if CrmAiAgent.where(account_id: account.id).count >= max

    agent = CrmAiAgent.new(account: account, enabled: false)
    CrmAiAgent.transaction do
      Crm::AiAgents::Config.apply!(agent, payload['config'].to_h)
      Crm::AiAgents::Versions.new(agent, user: user).record('created')
    end
    { 'agent_id' => agent.id, 'notice' => t('created', name: agent.name), 'link' => link(agent) }
  rescue ActiveRecord::RecordInvalid => e
    fail!('invalid', errors: e.record.errors.full_messages.to_sentence)
  end

  def adjust(account, payload, user)
    allowed!(account, user)
    agent = CrmAiAgent.find_by(account_id: account.id, id: payload['agent_id'])
    fail!('agent_gone') if agent.nil?

    Crm::AiAgents::Versions.new(agent, user: user).change_draft!(payload['changes'].to_h, revision: payload['revision'])
    { 'agent_id' => agent.id, 'notice' => t('drafted', name: agent.name), 'link' => link(agent) }
  rescue Crm::AiAgents::Versions::Outdated
    fail!('outdated')
  rescue ActiveRecord::RecordInvalid => e
    fail!('invalid', errors: e.record.errors.full_messages.to_sentence)
  end

  def allowed!(account, user)
    account_user = account.account_users.find_by(user_id: user&.id)
    fail!('not_allowed') unless account_user && (account_user.administrator? || account_user.allowed?('ai_agent_manage'))
  end

  def link(agent)
    { 'type' => 'link', 'label' => t('open_agent'), 'route' => 'crm_ai_agents_edit', 'params' => { 'agentId' => agent.id } }
  end

  def fail!(key, **)
    raise Crm::AiTeam::Decision::Failed, t("failed.#{key}", **)
  end

  def t(key, **)
    I18n.t("crm_ai_team.builder.approval.#{key}", **)
  end
end
