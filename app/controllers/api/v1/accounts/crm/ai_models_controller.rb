# The chat models of OpenRouter with their prices, for the model picker of the AI
# agents, the routers and the AI without an agent (Crm::Ai::OpenrouterCatalog).
# A public list: no key is sent and it costs nothing.
#   GET /crm/ai_models?provider=openrouter   { models: [{ id, name, input_price, output_price, ... }], error_code }
#   Prices in USD per 1M tokens. error_code 'unavailable' when OpenRouter did not answer and no list is kept.
class Api::V1::Accounts::Crm::AiModelsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents

  def index
    authorize CrmAiAgent, :index?
    raise ActiveRecord::RecordNotFound unless params[:provider].to_s == Crm::Ai::AccountProvider::OPENROUTER

    models = Crm::Ai::OpenrouterCatalog.models.map(&:to_h)
    render json: { models: models, error_code: models.empty? ? 'unavailable' : nil }
  end
end
