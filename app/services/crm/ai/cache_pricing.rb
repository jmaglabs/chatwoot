# What the prompt cache of a provider costs, for Crm::Ai::Pricing. OpenAI and Gemini use it on
# their own: almost all the input of a long call may be read from it or written to it.
module Crm::Ai::CachePricing
  # USD per 1M input tokens read from the prompt cache, by the price pages of OpenAI, Anthropic
  # and Google (26/12/2026). A model out of this list reads at its full input price.
  READ = {
    'gpt-6-luna' => 0.01, 'gpt-6.1-terra' => 0.05, 'gpt-6-sol' => 0.20, 'gpt-6.1-sol' => 0.10, 'gpt-6-astra' => 1.00,
    'gpt-5.6-luna' => 0.02, 'gpt-5.6-terra' => 0.20, 'gpt-5.6-sol' => 0.50, 'gpt-5.5' => 0.50, 'gpt-5.4' => 0.25,
    'gpt-5.4-mini' => 0.075, 'gpt-5.2' => 0.175, 'gpt-5.1' => 0.125, 'gpt-4.1' => 0.50, 'gpt-4.1-mini' => 0.10,
    'gpt-4o' => 1.25, 'gpt-4o-mini' => 0.075,
    'claude-fable-5-1' => 0.25, 'claude-fable-5' => 1.00, 'claude-opus-5-5' => 0.20, 'claude-opus-5' => 0.50,
    'claude-opus-4-8' => 0.50, 'claude-opus-4-5' => 0.50, 'claude-sonnet-5-5' => 0.10, 'claude-sonnet-5' => 0.20,
    'claude-sonnet-4-6' => 0.30, 'claude-sonnet-4-5' => 0.30, 'claude-haiku-4-5' => 0.10,
    'gemini-3.8-flash' => 0.075, 'gemini-3.6-flash' => 0.075, 'gemini-2.5-pro' => 0.075, 'gemini-3.5-flash-lite' => 0.03,
    'gemini-3.1-flash-lite' => 0.025, 'gemini-2.5-flash-lite' => 0.01
  }.freeze
  # The same, already announced: see Crm::Ai::Pricing::ANNOUNCED.
  ANNOUNCED = {
    Time.utc(2027, 1, 1) => { 'gemini-3.8-flash' => 0.15, 'gemini-3.7-flash' => 0.15, 'gemini-3.6-flash' => 0.15, 'gemini-2.5-pro' => 0.15 }
  }.freeze
  # A write, times the input price: the cache of 30 minutes (OpenAI) and of 5 (Anthropic), the ones in use here.
  WRITE_RATE = 1.25
  # Models that write to the cache on their own and charge for it (OpenAI, from GPT-5.6 on).
  # https://developers.openai.com/api/docs/guides/prompt-caching
  WRITES = %w[gpt-6-luna gpt-6.1-terra gpt-6-sol gpt-6.1-sol gpt-6-astra gpt-5.6-luna gpt-5.6-terra gpt-5.6-sol].freeze

  module_function

  # Tokens times price (USD per 1M) of the whole input. total includes what was read and written.
  def input_units(model, price, total:, read:, write:)
    ([total - read - write, 0].max * price) + (read * read_price(model, price).to_d) + (write * price * WRITE_RATE.to_d)
  end

  def read_price(model, price)
    Crm::Ai::Pricing.announced(ANNOUNCED, model) || READ.fetch(model, price)
  end

  def writes?(model)
    WRITES.include?(model)
  end
end
