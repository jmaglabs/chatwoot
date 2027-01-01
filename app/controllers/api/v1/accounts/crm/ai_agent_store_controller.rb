# The agent store (Crm::AiAgents::Store), for who manages the AI agents.
#
#   GET  /crm/ai_agent_store                -> the templates, which ones are hired and who can run the interview
#   POST /crm/ai_agent_store/hire           { key: } -> the agent, created turned off
#   POST /crm/ai_agent_store/interview      { messages:, provider: } -> { reply, ready }
#   POST /crm/ai_agent_store/proposal       { messages:, provider: } -> { name, description, instructions, handoff_message }
#   POST /crm/ai_agent_store/create_agent   { name:, description:, instructions:, handoff_message:, provider: }
# A blocked or failed AI call answers 422 with the reason code.
class Api::V1::Accounts::Crm::AiAgentStoreController < Api::V1::Accounts::Crm::BaseController
  include CrmAiAgentErrors

  requires_account_module :ai_agents
  rescue_from Crm::Ai::SetupAssistant::InvalidMessages, with: -> { render json: { error: 'invalid_messages' }, status: :unprocessable_entity }

  before_action -> { authorize CrmAiAgent, :create? }

  def show
    render json: summary
  end

  def hire
    return head :not_found unless store.hire(params[:key])

    render json: summary, status: :created
  end

  def interview
    render_outcome(assistant.reply(messages_param))
  end

  def proposal
    render_outcome(assistant.propose(messages_param))
  end

  def create_agent
    attributes = params.permit(:name, :instructions, :handoff_message).to_h
    attributes['routing_description'] = params[:description].to_s
    agent = store.create!(attributes, provider: params[:provider])
    render json: { agent_id: agent.id }, status: :created
  end

  private

  def store
    Crm::AiAgents::Store.new(Current.account, user: Current.user)
  end

  def assistant
    Crm::Ai::AgentInterview.new(Current.account, provider: params[:provider])
  end

  def messages_param
    Array(params[:messages]).map { |item| item.respond_to?(:permit) ? item.permit(:role, :content).to_h : {} }
  end

  def render_outcome(outcome)
    return render json: outcome.data if outcome.ok?

    render json: { error: 'failed', reason: outcome.reason }, status: :unprocessable_entity
  end

  def summary
    hired = store.hired
    {
      templates: Crm::AiAgents::Store::TEMPLATES.map { |key, area| template(key, area, hired[key]) },
      assistant_providers: Crm::Ai::SetupAssistant.providers(Current.account).map do |slug|
        { id: slug, model: Crm::Ai::AccountProvider.default_model_for(slug) }
      end
    }
  end

  def template(key, area, agent)
    text = ->(field) { Crm::AiAgents::Store.text(key, field) }
    { key: key, area: area, name: text.call(:name), tagline: text.call(:tagline), skills: text.call(:skills),
      note: text.call(:note), example: text.call(:example),
      agent: agent && { id: agent.id, name: agent.name, enabled: agent.enabled } }
  end
end
