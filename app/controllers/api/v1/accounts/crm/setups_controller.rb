# "Configuração inicial" of the account: whether it still opens by itself and
# what is already done (inboxes, AI keys, monthly limit, AI agents), and the
# administrator's answer when finishing or skipping it. Administrators only.
#
# The assistant of the first agent (Crm::Ai::SetupAssistant, with the account
# key and the cheapest model; it only proposes):
#   POST /crm/setup/assistant  { messages:, provider: }  -> { reply, ready }
#   POST /crm/setup/proposal   { messages:, provider: }  -> { facts, articles, agent }
#   POST /crm/setup/apply      { facts:, articles:, agent:, provider: } -> the agent, created turned off
# A blocked or failed AI call answers 422 with the reason code.
class Api::V1::Accounts::Crm::SetupsController < Api::V1::Accounts::Crm::BaseController
  include CrmAiAgentErrors

  requires_account_module :ai_agents
  rescue_from Crm::Ai::SetupAssistant::InvalidMessages, with: -> { render json: { error: 'invalid_messages' }, status: :unprocessable_entity }

  before_action :authorize_setup

  def show
    render json: summary
  end

  def update
    ending = params.require(:status).to_s
    return render json: { error: 'Invalid status' }, status: :unprocessable_entity unless Account::CRM_SETUP_ENDINGS.include?(ending)

    Current.account.finish_crm_setup!(ending, Current.user)
    render json: summary
  end

  def assistant
    render_outcome(setup_assistant.reply(list_param(:messages, %i[role content])))
  end

  def proposal
    render_outcome(setup_assistant.propose(list_param(:messages, %i[role content])))
  end

  def apply
    created = Crm::Ai::SetupApply.new(Current.account, user: Current.user)
                                 .perform(facts: params[:facts], articles: list_param(:articles, %i[title content]),
                                          agent: agent_param,
                                          provider: params[:provider] || setup_assistant.provider_slug)
    render json: { agent_id: created[:agent].id, facts_count: created[:facts_count], articles_count: created[:articles_count] },
           status: :created
  rescue Crm::Ai::SetupApply::Invalid => e
    render json: { message: e.message }, status: :unprocessable_entity
  end

  private

  def setup_assistant
    @setup_assistant ||= Crm::Ai::SetupAssistant.new(Current.account, provider: params[:provider])
  end

  def render_outcome(outcome)
    return render json: outcome.data if outcome.ok?

    render json: { error: 'failed', reason: outcome.reason }, status: :unprocessable_entity
  end

  def agent_param
    agent = params[:agent]
    agent.respond_to?(:permit) ? agent.permit(:name, :instructions, :handoff_message).to_h : {}
  end

  def list_param(key, fields)
    Array(params[key]).map { |item| item.respond_to?(:permit) ? item.permit(*fields).to_h : {} }
  end

  def authorize_setup
    authorize CrmAiSetting, action_name == 'show' ? :show? : :update?
  end

  def summary
    account = Current.account
    {
      status: account.crm_setup_status,
      inboxes: account.inboxes.order(:id).map { |inbox| { id: inbox.id, name: inbox.name, channel_type: inbox.channel_type } },
      ai_providers: Crm::Ai::AccountProvider.ready_providers(account),
      assistant_providers: Crm::Ai::SetupAssistant.providers(account).map do |slug|
        { id: slug, model: Crm::Ai::AccountProvider.default_model_for(slug) }
      end,
      monthly_budget_cents: CrmAiSetting.for(account).monthly_budget_cents,
      ai_agents_count: CrmAiAgent.where(account_id: account.id).count
    }
  end
end
