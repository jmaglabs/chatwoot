# Which AI agents answer in an inbox and after how many answers a conversation
# goes to a person. Takes effect right away. Administrators only.
#
#   PATCH add_agent_ids, remove_agent_ids: only what changes, so a screen left
#         open does not undo what another administrator did since
#         reply_limit: 1 to 200, for the whole conversation in this inbox
class Api::V1::Accounts::Inboxes::AiAgentsController < Api::V1::Accounts::BaseController
  include CrmAiAgentErrors

  requires_account_module :ai_agents
  before_action :fetch_inbox

  def show
    render_inbox
  end

  def update
    @inbox.with_lock do
      unlink_agents(ids_param(:remove_agent_ids))
      link_agents(ids_param(:add_agent_ids))
      @inbox.update!(ai_reply_limit: params[:reply_limit]) if params.key?(:reply_limit)
    end
    render_inbox
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :set_agent_bot?
  end

  def ids_param(key)
    Array(params[key]).map(&:to_i).uniq
  end

  def unlink_agents(ids)
    CrmAiAgentInbox.where(inbox_id: @inbox.id, crm_ai_agent_id: ids).destroy_all
  end

  def link_agents(ids)
    agents = account_agents.where(id: ids).order(:id).to_a
    raise_agent_gone if agents.size != ids.size

    linked = linked_ids
    agents.each { |agent| CrmAiAgentInbox.create!(inbox: @inbox, crm_ai_agent: agent) unless linked.include?(agent.id) }
  end

  def raise_agent_gone
    @inbox.errors.add(:base, CrmAiAgent.error_text(:agent_gone))
    raise ActiveRecord::RecordInvalid, @inbox
  end

  def account_agents
    CrmAiAgent.where(account_id: Current.account.id)
  end

  def linked_ids
    CrmAiAgentInbox.where(inbox_id: @inbox.id).pluck(:crm_ai_agent_id)
  end

  def render_inbox
    linked = linked_ids
    agents = account_agents.order(:name, :id).map do |agent|
      agent.slice(:id, :name, :role, :routing_description, :enabled).merge(linked: linked.include?(agent.id))
    end
    render json: { payload: { reply_limit: @inbox.ai_reply_limit, agents: agents } }
  end
end
