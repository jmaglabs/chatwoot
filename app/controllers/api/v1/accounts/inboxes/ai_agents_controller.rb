# Who answers in an inbox, one AI agent or one router, and after how many
# answers a conversation goes to a person. Takes effect right away.
# Administrators and the roles with ai_agent_manage, in the inboxes they are in.
#
#   PATCH answered_by: { type: 'agent' or 'router', id: } or null for nobody; it
#         takes the place of who answered before
#         reply_limit: 1 to 200, for the whole conversation in this inbox
#         typing_indicator: true or false, the customer sees "typing…" while
#         the AI prepares its answer (WhatsApp Cloud API and WAHA only)
#   Only what comes in the request changes.
class Api::V1::Accounts::Inboxes::AiAgentsController < Api::V1::Accounts::BaseController
  include CrmAiAgentErrors

  requires_account_module :ai_agents
  before_action :fetch_inbox

  def show
    render_inbox
  end

  def update
    @inbox.with_lock do
      choose_who_answers if params.key?(:answered_by)
      @inbox.update!(ai_reply_limit: params[:reply_limit]) if params.key?(:reply_limit)
      save_typing_indicator if params.key?(:typing_indicator)
    end
    render_inbox
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :ai_agents?
  end

  def save_typing_indicator
    on = ActiveModel::Type::Boolean.new.cast(params[:typing_indicator]) || false
    raise_typing_unsupported if on && !Crm::AiAgents::CustomerTyping.supported?(@inbox)
    @inbox.update!(ai_typing_indicator: on)
  end

  def raise_typing_unsupported
    @inbox.errors.add(:base, CrmAiAgent.error_text(:typing_indicator_unsupported))
    raise ActiveRecord::RecordInvalid, @inbox
  end

  def choose_who_answers
    agent, router = chosen
    agent_links.where.not(crm_ai_agent_id: agent&.id).destroy_all
    router_links.where.not(crm_ai_router_id: router&.id).destroy_all
    agent_links.create!(crm_ai_agent: agent) if agent && agent_links.empty?
    router_links.create!(crm_ai_router: router) if router && router_links.empty?
  end

  # [agent, router], one of them or none.
  def chosen
    return [nil, nil] if params[:answered_by].blank?

    choice = params.permit(answered_by: %i[type id])[:answered_by] || {}
    agent = agents.find_by(id: choice[:id]) if choice[:type] == 'agent'
    router = routers.find_by(id: choice[:id]) if choice[:type] == 'router'
    raise_choice_gone unless agent || router
    [agent, router]
  end

  def raise_choice_gone
    @inbox.errors.add(:base, CrmAiAgent.error_text(:agent_gone))
    raise ActiveRecord::RecordInvalid, @inbox
  end

  def agent_links
    CrmAiAgentInbox.where(inbox_id: @inbox.id)
  end

  def router_links
    CrmAiRouterInbox.where(inbox_id: @inbox.id)
  end

  def agents
    CrmAiAgent.where(account_id: Current.account.id).order(:name, :id)
  end

  def routers
    CrmAiRouter.where(account_id: Current.account.id).order(:name, :id)
  end

  def answered_by
    router_id = router_links.pick(:crm_ai_router_id)
    return { type: 'router', id: router_id } if router_id

    # More than one is from before this choice: the one that answers first.
    agent_id = CrmAiAgent.answering_in(@inbox).pick(:id) || agent_links.minimum(:crm_ai_agent_id)
    { type: 'agent', id: agent_id } if agent_id
  end

  def render_inbox
    render json: { payload: {
      reply_limit: @inbox.ai_reply_limit, answered_by: answered_by,
      typing_indicator: @inbox.ai_typing_indicator, typing_indicator_supported: Crm::AiAgents::CustomerTyping.supported?(@inbox),
      typing_indicator_marks_read: @inbox.channel.try(:provider) == 'whatsapp_cloud',
      agents: agents.map { |agent| agent.slice(:id, :name, :routing_description, :enabled) },
      routers: routers.includes(intents: :crm_ai_agent).map do |router|
        router.slice(:id, :name, :enabled).merge(agent_names: router.intents.map { |intent| intent.crm_ai_agent.name }.uniq)
      end
    } }
  end
end
