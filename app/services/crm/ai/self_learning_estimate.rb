# Cost estimate of a request to the Curador de conhecimento, in US dollar cents:
# the cost of reading one conversation (the average of the account's past
# self-learning calls, or the price of a typical call with the model of
# "Funções sem agente") times the conversations. A request above the amount
# the account chose (self_learning_confirm_cents), or above what is left of the
# monthly limit, needs a confirmation. An estimate only: the monthly limit of
# Configurações > Inteligência artificial still stops the reading.
# With the audit on (Curador e Auditor), each reading also rates: the criteria
# go into the prompt and the rating into the answer (audits: true).
# only: 'learn' leaves the rating out; 'evaluate' is the cost of the rating alone
# (Crm::Ai::AuditEstimate).
# A reading of a period stops when it spent cap_cents: CAP times the estimate.
# The sample includes the resposta rápida (its rule and shortcuts in, one reply out).
class Crm::Ai::SelfLearningEstimate
  SAMPLE_INPUT_TOKENS = 3_650
  SAMPLE_OUTPUT_TOKENS = 460
  AUDIT_INPUT_TOKENS = 500
  AUDIT_OUTPUT_TOKENS = 200
  HISTORY = 30.days
  CAP = 1.3

  def initialize(account, only: nil)
    @account = account
    @only = only
  end

  def payload(count)
    per_conversation = per_conversation_cents
    total = (per_conversation * count).round(4)
    remaining = Crm::Ai::Budget.new(@account).remaining_cents&.to_f
    { count: count, basis: basis, per_conversation_cents: per_conversation.round(4),
      total_cents: total, cap_cents: (total * CAP).round(4), remaining_cents: remaining, confirm_cents: confirm_cents,
      needs_confirmation: total > confirm_cents || (!remaining.nil? && total > remaining),
      over_budget: !remaining.nil? && total > remaining, audits: audits? }
  end

  def per_conversation_cents
    return review_estimate.per_review_cents if rates_only?

    (history_cents || price(SAMPLE_INPUT_TOKENS, SAMPLE_OUTPUT_TOKENS)).to_f + (audits? ? price(AUDIT_INPUT_TOKENS, AUDIT_OUTPUT_TOKENS).to_f : 0)
  end

  private

  def audits?
    return @audits if defined?(@audits)

    @audits = @only != Crm::Ai::SelfLearningRequest::LEARN && Crm::Ai::AuditPart.new(@account).on?
  end

  def rates_only?
    @only == Crm::Ai::SelfLearningRequest::EVALUATE
  end

  def basis
    return review_estimate.basis if rates_only?

    history_cents ? 'history' : 'price'
  end

  def review_estimate
    @review_estimate ||= Crm::Ai::AuditEstimate.new(@account, CrmAiAuditSetting.for(@account))
  end

  def price(input, output)
    Crm::Ai::Pricing.cost_cents(model: model, input_tokens: input, output_tokens: output)
  end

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
