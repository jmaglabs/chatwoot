json.settings do
  json.id @setting.id
  json.enabled @setting.enabled
  json.monthly_budget_cents @setting.monthly_budget_cents
  json.provider @setting.provider
  json.model @setting.model
  json.alert_threshold_percent @setting.alert_threshold_percent
  json.self_learning_enabled @setting.self_learning_enabled
  # Never the key itself: only whether there is one and its last characters.
  json.api_key_present @setting.api_key_present?
  json.api_key_hint @setting.api_key_hint
  json.api_key_updated_at @setting.api_key_updated_at&.iso8601
  json.api_base_url @setting.api_base_url
  json.openrouter_api_key_present @setting.openrouter_api_key_present?
  json.openrouter_api_key_hint @setting.openrouter_api_key_hint
  json.openrouter_api_key_updated_at @setting.openrouter_api_key_updated_at&.iso8601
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

# Why AI calls are blocked right now (disabled, provider_missing, over_budget)
# or null when they can run. Screens use it to warn before relying on AI.
json.blocked_reason @blocked_reason&.to_s

# Only booleans and model names: the key never comes back.
json.provider_status do
  json.configured @provider.configured?
  json.default_provider Crm::Ai::AccountProvider::DEFAULT_PROVIDER
  json.effective_provider @provider.provider
  # Model of AI without an agent and of agents that keep the default.
  json.effective_model @provider.model
  json.providers Crm::Ai::AccountProvider::PROVIDERS do |slug|
    json.id slug
    json.default_model @provider.default_model_for(slug)
    json.models Crm::Ai::Pricing.models_for(slug)
  end
  # Agents with a chosen model: the screen warns before a provider change resets it.
  json.agents CrmAiAgent.where(account_id: @setting.account_id).where.not(model: nil).order(:name, :id) do |agent|
    json.id agent.id
    json.name agent.name
    json.model agent.model
    json.provider Crm::Ai::Pricing.provider_of(agent.model)
  end
end
