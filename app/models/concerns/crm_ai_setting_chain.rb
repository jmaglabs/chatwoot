# ai_chain of CrmAiSetting: the main AI of the account and its reserves, in order, each one a saved
# key with a model: [{ provider:, key_id:, model: }] (Crm::Ai::AccountChain).
module CrmAiSettingChain
  extend ActiveSupport::Concern

  included do
    # Before the choices of the account, which may be the main AI.
    before_validation :normalize_ai_chain, if: :ai_chain_changed_now?
    validate :ai_chain_usable, if: :ai_chain_changed_now?
  end

  private

  # Older data migrations save this model before this column exists.
  def ai_chain_changed_now?
    has_attribute?(:ai_chain) && ai_chain_changed?
  end

  def normalize_ai_chain
    self.ai_chain = Array(ai_chain).grep(Hash).map do |item|
      item = item.stringify_keys
      { 'provider' => item['provider'].to_s.strip.downcase, 'key_id' => item['key_id'].to_i, 'model' => item['model'].to_s.strip }
    end
  end

  def ai_chain_usable
    problem = ai_chain_problem
    errors.add(:ai_chain, self.class.error_text(problem, count: Crm::Ai::AccountChain::MAX)) if problem
  end

  def ai_chain_problem
    return :ai_chain_too_long if ai_chain.size > Crm::Ai::AccountChain::MAX
    return :ai_chain_repeated if ai_chain.uniq.size < ai_chain.size

    ai_chain.lazy.filter_map { |item| ai_chain_item_problem(item) }.first
  end

  def ai_chain_item_problem(item)
    key = Crm::Ai::AccountChain.key_of(account, item['provider'], item['key_id'])
    return :ai_chain_key_gone if key.nil?

    code = Crm::Ai::ProviderChoice.new(account, item['provider'], item['model'], key: key).errors.first&.last
    code == :model_blank ? :ai_chain_model_blank : code
  end

  # The main AI brings its own model.
  def model_of_choice(provider, model)
    model.to_s.strip.presence unless provider.nil? || provider == Crm::Ai::AccountProvider::ACCOUNT
  end
end
