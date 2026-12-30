# The main AI of the account and its reserves (Configurações da IA > IA principal e reservas): a list
# of saved keys, each with a model, in order. The first is the main one, used by the Equipe de IA, by AI
# without an agent and by whoever chose "IA principal da conta" (AccountProvider::ACCOUNT); the others answer, in order, when an AI fails, also
# the one an agent chose for itself. Without a list, only the agents with an AI of their own work, without a reserve.
#
#   chain = Crm::Ai::AccountChain.new(account)
#   chain.main                 # => Crm::Ai::AccountProvider, or nil
#   chain.candidates(provider) # => who may answer a call, in order, starting with provider
class Crm::Ai::AccountChain
  MAX = 10

  # The key record of an item, whatever its state, or nil when it is not of this account.
  def self.key_of(account, provider, id)
    model = provider == Crm::Ai::AccountProvider::OPENROUTER ? CrmAiVoiceKey : CrmAiProviderKey
    model.find_by(account_id: account.id, provider: provider, id: id)
  end

  def initialize(account, settings: nil)
    @account = account
    @settings = settings || CrmAiSetting.for(account)
  end

  # The items that can be used now, in order: a key turned off (OpenRouter) is left out.
  def providers
    @providers ||= @settings.ai_chain.filter_map do |item|
      key = self.class.key_of(@account, item['provider'], item['key_id'])
      next if key.nil? || (key.is_a?(CrmAiVoiceKey) && !key.enabled)

      Crm::Ai::AccountProvider.new(@account, provider: item['provider'], model: item['model'], key: key)
    end
  end

  def main
    providers.first
  end

  # The item that costs less for a call of this size, or nil. For small work done often.
  def cheapest(input_tokens:, output_tokens:)
    providers.select(&:configured?).min_by do |item|
      Crm::Ai::Pricing.estimate_cents(model: item.model, input_tokens: input_tokens, output_tokens: output_tokens + item.options.reasoning_tokens)
    end
  end

  # The key of the provider in the list, or nil: the one saved with this model, else the first one.
  def key_for(provider, model = nil)
    items = providers.select { |item| item.provider == provider }
    (items.find { |item| item.model == model } || items.first)&.key
  end

  # Who may answer a call, in order: the AI chosen, then the reserves. One whose key was refused a
  # moment ago is skipped while there is another. The block leaves out who cannot take this call.
  # Nobody when no provider was chosen: that is AI turned off, and a reserve never turns it on.
  def candidates(chosen, &)
    return [] if chosen.provider.blank?

    all = in_order(chosen)
    all = all.select(&) if block_given?
    all.reject(&:resting?).presence || all
  end

  private

  def in_order(chosen)
    [chosen, *providers.reject { |item| item.same?(chosen) }].select(&:configured?)
  end
end
