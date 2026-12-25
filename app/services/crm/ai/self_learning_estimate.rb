# Cost estimate of a request to the Curador de conhecimento, in US dollar cents:
# the cost of reading one conversation (the average of the account's past
# self-learning calls, or the price of a typical call with the model of
# "Funções sem agente") times the conversations. A request above the amount
# the account chose (self_learning_confirm_cents), or above what is left of the
# monthly limit, needs a confirmation. An estimate only: the monthly limit of
# Configurações > Inteligência artificial still stops the reading.
class Crm::Ai::SelfLearningEstimate
  SAMPLE_INPUT_TOKENS = 3_500
  SAMPLE_OUTPUT_TOKENS = 400
  HISTORY = 30.days

  def initialize(account)
    @account = account
  end

  def payload(count)
    per_conversation = per_conversation_cents
    total = (per_conversation * count).round(4)
    remaining = Crm::Ai::Budget.new(@account).remaining_cents&.to_f
    { count: count, basis: history_cents ? 'history' : 'price', per_conversation_cents: per_conversation.round(4),
      total_cents: total, remaining_cents: remaining, confirm_cents: confirm_cents,
      needs_confirmation: total > confirm_cents || (!remaining.nil? && total > remaining),
      over_budget: !remaining.nil? && total > remaining }
  end

  def per_conversation_cents
    (history_cents || Crm::Ai::Pricing.cost_cents(model: model, input_tokens: SAMPLE_INPUT_TOKENS,
                                                  output_tokens: SAMPLE_OUTPUT_TOKENS)).to_f
  end

  private

  def confirm_cents
    settings = CrmAiSetting.for(@account)
    settings.learning_columns? ? settings.self_learning_confirm_cents : 100
  end

  def history_cents
    return @history_cents if defined?(@history_cents)

    @history_cents = CrmAiUsage.where(account_id: @account.id, feature: Crm::Ai::SelfLearning::FEATURE, status: 'ok',
                                      created_at: HISTORY.ago..).average(:cost_cents)&.to_f
  end

  def model
    Crm::Ai::AccountProvider.without_agent(@account).model ||
      CrmAiAgent.where(account_id: @account.id).where.not(model: nil).order(:id).pick(:model)
  end
end
