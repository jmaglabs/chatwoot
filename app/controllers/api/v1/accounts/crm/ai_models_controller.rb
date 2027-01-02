# The OpenRouter models for the pickers of the AI agents. Public lists: no key is sent and they cost nothing.
#   GET /crm/ai_models?provider=openrouter              chat models with prices (Crm::Ai::OpenrouterCatalog),
#                                                       for the agents, the routers and the main AI
#   GET /crm/ai_models?provider=openrouter&kind=image   models that create images (Crm::Ai::MediaCreation::Catalog)
#   GET /crm/ai_models?provider=openrouter&kind=video   models that create videos, with the price per second
#   { models: [{ id, name, ... }], error_code }
#   Chat prices in USD per 1M tokens, video prices in USD per second. error_code 'unavailable' when
#   OpenRouter did not answer and no list is kept.
class Api::V1::Accounts::Crm::AiModelsController < Api::V1::Accounts::Crm::BaseController
  # The AI of the account (keys, main AI, budget and usage) serves every system.
  account_system :any
  requires_account_module :ai_agents

  def index
    authorize CrmAiAgent, :index?
    raise ActiveRecord::RecordNotFound unless params[:provider].to_s == Crm::Ai::AccountProvider::OPENROUTER

    models = models_of_kind.map(&:to_h)
    render json: { models: models, error_code: models.empty? ? 'unavailable' : nil }
  end

  private

  def models_of_kind
    case params[:kind].to_s
    when '' then Crm::Ai::OpenrouterCatalog.models
    when 'image' then Crm::Ai::MediaCreation::Catalog.images
    when 'video' then Crm::Ai::MediaCreation::Catalog.videos
    else raise ActiveRecord::RecordNotFound
    end
  end
end
