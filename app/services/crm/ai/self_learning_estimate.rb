# Cost estimate of a request to the Curador de conhecimento, in US dollar cents:
# the tokens of reading one conversation (Crm::Ai::ReadingTokens, from the text of the
# ones it would read, sample) with the price of the AI that reads each one
# (Crm::Ai::ConversationModels), times the conversations. A request above the amount the account chose (self_learning_confirm_cents),
# or above what is left of the monthly limit, needs a confirmation. An estimate only: the
# monthly limit of Configurações > Inteligência artificial still stops the reading.
# With the audit on (Curador e Auditor), each reading also rates the conversations where the
# customer wrote: the criteria go into the prompt and the rating into the answer (audits: true).
# only: 'learn' leaves the rating out; 'evaluate' is the cost of the rating alone.
# A reading of a period stops when it spent cap_cents: CAP times the estimate.
class Crm::Ai::SelfLearningEstimate
  CAP = 1.3

  # sample: the Crm::Ai::ReadingSample of the conversations to read (nil: typical ones).
  def initialize(account, only: nil, sample: nil)
    @account = account
    @only = only
    @sample = sample || Crm::Ai::ReadingSample.new(Conversation.none)
  end

  # extra_cents: what the same request also spends, besides reading count conversations.
  def payload(count, extra_cents: 0)
    per_conversation = per_conversation_cents(count)
    total = ((per_conversation * count) + extra_cents).round(4)
    remaining = Crm::Ai::Budget.new(@account).remaining_cents&.to_f
    { count: count, per_conversation_cents: per_conversation.round(4),
      total_cents: total, cap_cents: (total * CAP).round(4), remaining_cents: remaining, confirm_cents: confirm_cents,
      needs_confirmation: total > confirm_cents || (!remaining.nil? && total > remaining),
      over_budget: !remaining.nil? && total > remaining, audits: audits? }
  end

  # count: how many the reading takes (each one may add a title to the next calls).
  def per_conversation_cents(count = 0)
    shares = Crm::Ai::ConversationModels.new(@account).shares(@sample.sampled_ids)
    shares.sum { |(provider, model), share| cents(provider, model, count) * share }
  end

  private

  def cents(provider, model, count)
    input, output = Crm::Ai::ReadingTokens.new(@account, @sample, learns: !rates_only?, rates: audits?, count: count, provider: provider).average
    Crm::Ai::Pricing.estimate_cents(model: model, input_tokens: input.round, output_tokens: output.round).to_f
  end

  def audits?
    return @audits if defined?(@audits)

    @audits = rates_only? || (@only != Crm::Ai::SelfLearningRequest::LEARN && Crm::Ai::AuditPart.new(@account).on?)
  end

  def rates_only?
    @only == Crm::Ai::SelfLearningRequest::EVALUATE
  end

  def confirm_cents
    settings = CrmAiSetting.for(@account)
    settings.learning_columns? ? settings.self_learning_confirm_cents : 100
  end
end
