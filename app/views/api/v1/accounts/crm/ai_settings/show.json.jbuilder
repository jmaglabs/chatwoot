json.settings do
  json.id @setting.id
  json.enabled @setting.enabled
  json.monthly_budget_cents @setting.monthly_budget_cents
  json.alert_threshold_percent @setting.alert_threshold_percent
  json.self_learning_enabled @setting.self_learning_enabled
  # The main AI (first) and its reserves, in order: [{ provider, key_id, model }].
  json.ai_chain @setting.ai_chain
  # AI that runs without an agent; null = off, "account" = the main AI. AI agents never use it.
  json.agentless_provider @setting.agentless_provider
  json.agentless_model @setting.agentless_model
  # What a new agent starts with, and the language and tone of every agent (null = the customer's language, polite).
  json.default_agent_provider @setting.default_agent_provider
  json.default_agent_model @setting.default_agent_model
  json.agent_language @setting.agent_language
  json.agent_tone @setting.agent_tone
  # Web search of the agents (Crm::Ai::WebSearch).
  json.web_search_allowed @setting.web_search_allowed
  json.web_search_default @setting.web_search_default
  json.web_search_max_per_conversation @setting.web_search_max_per_conversation
  json.web_search_provider @setting.web_search_provider
  json.web_search_fallback_provider @setting.web_search_fallback_provider
  json.encryption_available CrmAiSetting.encryption_available?
  json.updated_at @setting.updated_at&.iso8601
end

json.usage do
  month = @budget.month_range
  json.timezone @budget.timezone
  json.period_start month.begin.iso8601
  json.period_end month.end.iso8601
  json.budget_cents @budget.budget_cents
  json.spent_cents @budget.spent_this_month_cents.to_f
  json.remaining_cents @budget.remaining_cents&.to_f
  json.percent_used @budget.percent_used
  json.threshold_reached @budget.threshold_reached?
  json.calls_total @calls_by_feature.values.sum
  json.features(@calls_by_feature.keys.map(&:first).uniq.sort) do |feature|
    statuses = @calls_by_feature.select { |(name, _status), _count| name == feature }.transform_keys(&:last)
    json.feature feature
    json.calls statuses.values.sum
    json.ok statuses.fetch('ok', 0)
    json.errors statuses.fetch('error', 0)
    json.blocked statuses.slice(*CrmAiUsage::BLOCKED_STATUSES).values.sum
    json.cost_cents @cost_by_feature.fetch(feature, 0).to_f
  end
end

# Why no AI of the account can run right now (disabled, provider_missing,
# over_budget) or null when an agent or AI without an agent can. Screens use it to warn before relying on AI.
json.blocked_reason @blocked_reason&.to_s

# Who uses the main AI of the account and who has an AI of its own.
json.account_ai do
  json.ready @readiness.main?
  json.max Crm::Ai::AccountChain::MAX
  users = @agents_by_provider.values.flatten.map { |agent| [agent, 'agent'] } + @routers.map { |router| [router, 'router'] }
  users.partition { |record, _kind| record.provider == Crm::Ai::AccountProvider::ACCOUNT }.zip(%w[used_by others]).each do |list, name|
    json.set! name do
      json.array! list do |record, kind|
        json.kind kind
        json.id record.id
        json.name record.name
        json.provider record.provider
        json.model record.model
      end
    end
  end
end

# Never the keys: only whether there is one, its last characters and who uses it. keys: all the
# ones saved of the provider; key_*: the first one, used outside the list of the main AI.
# OpenRouter: one key for chat, photos, audios and voices (its voice key); enabled: its
# switch, which turns all of it on or off; catalog: its models come from GET /crm/ai_models;
# voice_agents: the agents that speak with its voices; media_agents: the agents that create images and videos.
json.provider_status do
  json.configured @ready_providers.any?
  json.agentless_ready @readiness.choice_ready?(@setting.agentless_provider, @setting.agentless_model)
  json.providers Crm::Ai::AccountProvider::PROVIDERS do |slug|
    openrouter = slug == Crm::Ai::AccountProvider::OPENROUTER
    keys = (openrouter ? @keys_by_service : @provider_keys).fetch(slug, [])
    key = keys.first
    json.id slug
    json.default_model Crm::Ai::AccountProvider.default_model_for(slug)
    json.models openrouter ? [] : Crm::Ai::Pricing.models_for(slug)
    json.catalog openrouter
    json.enabled @ready_providers.include?(slug)
    json.takes_audio Crm::Ai::ModelOptions.takes_audio?(slug)
    json.models_without_audio Crm::Ai::ModelOptions.models_without('audio', slug)
    json.models_without_images Crm::Ai::ModelOptions.models_without('image', slug)
    json.key_present key.present?
    json.key_hint key&.api_key_hint
    json.key_updated_at key&.api_key_updated_at&.iso8601
    json.api_base_url key&.api_base_url
    json.keys keys do |saved|
      json.id saved.id
      json.name saved.name
      json.key_hint saved.api_key_hint
      json.key_updated_at saved.api_key_updated_at&.iso8601
      json.api_base_url saved.api_base_url
      json.enabled !openrouter || saved.enabled
      # The provider refused it (unauthorized, payment_required) and it did not work since.
      json.last_error_code saved.last_error_code
      json.last_error_at saved.last_error_at&.iso8601
    end
    json.agentless @setting.agentless_provider == slug
    json.agents @agents_by_provider.fetch(slug, []) do |agent|
      json.id agent.id
      json.name agent.name
    end
    next unless openrouter

    json.voice_agents @openrouter_voice_agents do |agent|
      json.id agent.id
      json.name agent.name
    end
    json.media_agents @openrouter_media_agents do |agent|
      json.id agent.id
      json.name agent.name
    end
  end
end

# Web search services: never the keys, only whether there is one, its last characters and whether it is on.
json.web_search do
  json.max_per_conversation_limit Crm::Ai::WebSearch::MAX_PER_CONVERSATION
  json.providers Crm::Ai::WebSearch::PROVIDER_IDS do |slug|
    key = @web_search_keys[slug]
    json.id slug
    json.reads_pages Crm::Ai::WebSearch.reads_pages?(slug)
    json.key_present key.present?
    json.key_hint key&.api_key_hint
    json.key_updated_at key&.api_key_updated_at&.iso8601
    json.enabled key.present? && key.enabled
    # Searches that worked this month and the most the account allows (null: no limit).
    json.monthly_limit key&.monthly_limit
    json.searches_this_month key ? key.searches_this_month : 0
  end
end

# Voices of the Respostas em áudio: never the keys. Each service has a key of its own;
# ready: an agent can speak with it now. price_per_thousand: USD per 1.000 characters
# read (price_per_thousand_max: the dearest model, when the service has several); default_voice: null when the agent must choose one; speed: the speed setting works.
json.voice do
  json.providers Crm::Ai::Voice::PROVIDER_IDS do |slug|
    key = @voice_keys[slug]
    service = Crm::Ai::Voice.provider_class(slug)
    json.id slug
    json.key_present key.present?
    json.key_hint key&.api_key_hint
    json.key_updated_at key&.api_key_updated_at&.iso8601
    json.enabled key.present? && key.enabled
    json.ready @voice_ready.include?(slug)
    json.price_per_thousand Crm::Ai::Voice.price_per_thousand(slug)
    json.price_per_thousand_max Crm::Ai::Voice.max_price_per_thousand(slug)
    json.default_voice service.default_voice
    json.speed service.speed?
  end
end
