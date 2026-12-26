# Cost estimate of the daily audit, shown before it is turned on: the cost of
# one rating (the average of the account's past audit calls, or the price of a
# typical call with the model of "Funções sem agente"), how many conversations
# a day it would rate (the average of the last 7 days, up to the limit of the Curador e Auditor;
# with no limit, all of them, and max_daily_cents is nil)
# and the cost a day and a month, in US dollar cents. An estimate only: the
# monthly limit of Configurações > Inteligência artificial still applies.
class Crm::Ai::AuditEstimate
  SAMPLE_INPUT_TOKENS = 3_000
  SAMPLE_OUTPUT_TOKENS = 400
  HISTORY = 30.days
  RECENT_DAYS = 7
  MONTH_DAYS = 30

  def initialize(account, setting)
    @account = account
    @setting = setting
  end

  def payload
    per_review = per_review_cents
    limit = Crm::Ai::DailyLimit.new(@account).size
    per_day = [expected_per_day, limit].compact.min
    { basis: basis, model: history_cents ? nil : model, per_review_cents: per_review.round(4),
      reviews_per_day: per_day, daily_cents: (per_review * per_day).round(4),
      monthly_cents: (per_review * per_day * MONTH_DAYS).round(2),
      max_daily_cents: limit && (per_review * limit).round(4) }
  end

  def basis
    history_cents ? 'history' : 'price'
  end

  # The cost of one rating (also used by Auditoria da IA > Conversas).
  def per_review_cents
    (history_cents || Crm::Ai::Pricing.cost_cents(model: model, input_tokens: SAMPLE_INPUT_TOKENS,
                                                  output_tokens: SAMPLE_OUTPUT_TOKENS)).to_f
  end

  private

  def history_cents
    return @history_cents if defined?(@history_cents)

    @history_cents = CrmAiUsage.where(account_id: @account.id, feature: Crm::Ai::DailyAudit::FEATURE, status: 'ok',
                                      created_at: HISTORY.ago..).average(:cost_cents)&.to_f
  end

  def model
    Crm::Ai::AccountProvider.without_agent(@account).model ||
      CrmAiAgent.where(account_id: @account.id).where.not(model: nil).order(:id).pick(:model)
  end

  def expected_per_day
    replies = Message.where(account_id: @account.id, message_type: :outgoing, private: false,
                            sender_type: %w[User AgentBot], created_at: RECENT_DAYS.days.ago..)
    replies = replies.where(inbox_id: @setting.inbox_ids) if @setting.inbox_ids.present?
    (replies.distinct.count(:conversation_id) / RECENT_DAYS.to_f).ceil
  end
end
