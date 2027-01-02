# Data of Configurações > Inteligência artificial: settings, keys per provider (never the key itself),
# who uses each one and this month's usage. Shared by the endpoints that change any of it, which all
# answer with the same view.
module CrmAiSettingsSummary
  extend ActiveSupport::Concern

  SUMMARY_VIEW = 'api/v1/accounts/crm/ai_settings/show'.freeze

  private

  def render_summary
    load_summary
    render SUMMARY_VIEW
  end

  def load_summary
    @setting = CrmAiSetting.for(Current.account)
    @blocked_reason = Crm::Ai::Client.account_blocked_reason(Current.account)
    @contact_memory_ai = Crm::Ai::ContactMemoryReading.provider_for(Current.account, settings: @setting)
    load_usage
    load_providers
    load_web_search
    load_voice
  end

  def load_usage
    @budget = Crm::Ai::Budget.new(Current.account, settings: @setting)
    month_usages = CrmAiUsage.where(account_id: Current.account.id).created_between(@budget.month_range)
    @calls_by_feature = month_usages.group(:feature, :status).count
    @cost_by_feature = month_usages.group(:feature).sum(:cost_cents)
  end

  # OpenRouter's key is its voice key (one key for everything): it comes in load_voice.
  def load_providers
    @provider_keys = CrmAiProviderKey.where(account_id: Current.account.id).order(:id).group_by(&:provider)
    @readiness = Crm::Ai::Readiness.new(Current.account, settings: @setting)
    @ready_providers = @readiness.providers
    load_agents
  end

  def load_agents
    @agents_by_provider = chat_records(CrmAiAgent).where.not(provider: nil)
                                                  .order(:name, :id).select(:id, :name, :provider, :model).group_by(&:provider)
    @routers = chat_records(CrmAiRouter).where.not(provider: nil).order(:name, :id).select(:id, :name, :provider, :model)
    load_media_agents
  end

  def load_media_agents
    @openrouter_voice_agents = chat_records(CrmAiAgent).where(voice_provider: Crm::Ai::AccountProvider::OPENROUTER)
                                                       .where.not(voice_reply: 'off').order(:name, :id).select(:id, :name)
    @openrouter_media_agents = chat_records(CrmAiAgent).where.not(media_creation: 'off').order(:name, :id).select(:id, :name)
  end

  # The AI agents and the routers are of the Chat: who is not in it reads the summary without who uses each AI.
  def chat_records(model)
    records = model.where(account_id: Current.account.id)
    Current.account_user.system?(AccountSystems::CHAT) ? records : records.none
  end

  def load_web_search
    @web_search_keys = CrmAiWebSearchKey.where(account_id: Current.account.id).index_by(&:provider)
  end

  def load_voice
    @keys_by_service = CrmAiVoiceKey.where(account_id: Current.account.id).order(:id).group_by(&:provider)
    @voice_keys = @keys_by_service.transform_values(&:first)
    @voice_ready = Crm::Ai::Voice.ready_providers(Current.account)
  end
end
