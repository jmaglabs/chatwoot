# Estimated cost of CRM AI calls, in account currency cents (BRL).
#
# Prices are USD per 1M tokens [input, output], from the providers' public price
# lists (same values as the RubyLLM registry, December 2026). A model id with a
# date suffix (e.g. "claude-haiku-4-5-20251001") uses its base entry.
#
# Unknown model: priced as UNKNOWN_MODEL_PRICE, the most expensive common tier,
# so an estimate errs on the side of spending less than the budget.
#
# Super Admin can override prices and the exchange rate with the JSON setting
# CRM_AI_PRICING, e.g.
#   { "usd_brl": 5.4, "models": { "my-model": { "input": 0.5, "output": 2 } } }
# Invalid JSON or entries are ignored (the table below is used).
module Crm::Ai::Pricing
  CONFIG_KEY = 'CRM_AI_PRICING'.freeze
  MODELS = {
    'openai' => {
      'gpt-6-luna' => [0.10, 0.50], 'gpt-6.1-terra' => [1.00, 5.00], 'gpt-6-sol' => [2.00, 10.00],
      'gpt-6.1-sol' => [2.00, 10.00], 'gpt-6-astra' => [10.00, 50.00], 'gpt-5.6-luna' => [0.20, 1.20],
      'gpt-5.6-terra' => [2.00, 12.00], 'gpt-5.6-sol' => [4.00, 20.00], 'gpt-5.5' => [5.00, 30.00],
      'gpt-5.4' => [2.50, 15.00], 'gpt-5.4-mini' => [0.75, 4.50], 'gpt-5.2' => [1.75, 14.00],
      'gpt-5.1' => [1.25, 10.00], 'gpt-5' => [1.25, 10.00], 'gpt-5-mini' => [0.25, 2.00],
      'gpt-4.1' => [2.00, 8.00], 'gpt-4.1-mini' => [0.40, 1.60], 'gpt-4o' => [2.50, 10.00], 'gpt-4o-mini' => [0.15, 0.60]
    },
    'anthropic' => {
      'claude-fable-5-1' => [10.00, 50.00], 'claude-fable-5' => [10.00, 50.00], 'claude-opus-5-5' => [4.00, 20.00],
      'claude-opus-5' => [5.00, 25.00], 'claude-opus-4-8' => [5.00, 25.00], 'claude-opus-4-5' => [5.00, 25.00],
      'claude-sonnet-5-5' => [2.00, 10.00], 'claude-sonnet-5' => [2.00, 10.00], 'claude-sonnet-4-6' => [3.00, 15.00],
      'claude-sonnet-4-5' => [3.00, 15.00], 'claude-haiku-4-5' => [1.00, 5.00]
    },
    'gemini' => {
      'gemini-3.8-flash' => [0.75, 3.75], 'gemini-3.7-flash' => [0.75, 3.75], 'gemini-3.6-flash' => [0.75, 3.75],
      'gemini-3.5-flash' => [1.50, 9.00], 'gemini-3.5-flash-lite' => [0.30, 2.50], 'gemini-3.1-flash-lite' => [0.25, 1.50],
      'gemini-2.5-pro' => [1.25, 10.00], 'gemini-2.5-flash' => [0.30, 2.50], 'gemini-2.5-flash-lite' => [0.10, 0.40]
    }
  }.freeze
  UNKNOWN_MODEL_PRICE = [10.00, 50.00].freeze
  # Conservative exchange rate (above the usual market rate) so estimates do not undercount.
  USD_BRL = 6.0
  TOKENS_PER_UNIT = 1_000_000

  class << self
    # Known model ids of a provider, for the settings screen.
    def models_for(provider)
      MODELS.fetch(provider.to_s, {}).keys
    end

    # [input, output] USD per 1M tokens.
    def price_for(model)
      name = model.to_s
      override_models[name] || table_price(name) || UNKNOWN_MODEL_PRICE
    end

    def known?(model)
      name = model.to_s
      override_models.key?(name) || table_price(name).present?
    end

    def usd_brl
      rate = overrides['usd_brl']
      rate.is_a?(Numeric) && rate.positive? ? rate.to_d : USD_BRL.to_d
    end

    # Cost in account currency cents, 6 decimals.
    def cost_cents(model:, input_tokens:, output_tokens:)
      input_price, output_price = price_for(model)
      usd = ((input_tokens.to_i * input_price.to_d) + (output_tokens.to_i * output_price.to_d)) / TOKENS_PER_UNIT
      (usd * usd_brl * 100).round(6)
    end

    private

    def table_price(name)
      flat = MODELS.values.reduce(:merge)
      return flat[name] if flat.key?(name)

      base = flat.keys.select { |key| name.start_with?("#{key}-") && name.delete_prefix("#{key}-").match?(/\A\d{6,8}\z/) }.max_by(&:length)
      flat[base] if base
    end

    def override_models
      models = overrides['models']
      return {} unless models.is_a?(Hash)

      models.each_with_object({}) do |(name, price), result|
        next unless price.is_a?(Hash)

        input = price['input']
        output = price['output']
        next unless [input, output].all? { |value| value.is_a?(Numeric) && !value.negative? }

        result[name.to_s] = [input, output]
      end
    end

    def overrides
      raw = InstallationConfig.find_by(name: CONFIG_KEY)&.value
      parsed = raw.is_a?(String) ? JSON.parse(raw.presence || '{}') : raw
      parsed.is_a?(Hash) ? parsed.stringify_keys : {}
    rescue JSON::ParserError
      {}
    end
  end
end
