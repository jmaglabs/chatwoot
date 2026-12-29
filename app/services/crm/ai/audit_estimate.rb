# Cost estimate of the daily audit, shown before it is turned on: the cost of
# one rating (the average of the account's past audit calls, from MIN_HISTORY of them on, or
# the price of a typical call with the main AI of the account), how many conversations
# in the chosen statuses where the customer wrote a day it would rate (the average of the last 7 days, up to the limit of the Curador e Auditor;
# with no limit, all of them, and max_daily_cents is nil), the calls with something to rate (Crm::Ai::CallsEstimate)
# and the cost a day and a month, in US dollar cents. An estimate only: the
# monthly limit of Configurações > Inteligência artificial still applies.
class Crm::Ai::AuditEstimate
  SAMPLE_INPUT_TOKENS = 3_000
  SAMPLE_OUTPUT_TOKENS = 400
  HISTORY = 30.days
  MIN_HISTORY = 30
  RECENT_DAYS = 7
  MONTH_DAYS = 30

  def initialize(account, setting)
    @account = account
    @setting = setting
  end

  def payload
    per_review = per_review_cents
    limit = Crm::Ai::DailyLimit.new(@account).size
    per_day = [expected_per_day + calls.per_day, limit].compact.min
    daily = (per_review * per_day) + calls.audio_daily_cents
    { basis: basis, model: history_cents ? nil : model, per_review_cents: per_review.round(4),
      reviews_per_day: per_day, daily_cents: daily.round(4),
      monthly_cents: (daily * MONTH_DAYS).round(2),
      max_daily_cents: limit && ((per_review * limit) + calls.audio_daily_cents).round(4) }
  end

  def basis
    history_cents ? 'history' : 'price'
  end

  # The cost of one rating (also used by Auditoria da IA > Conversas).
  def per_review_cents
    (history_cents ||
      Crm::Ai::Pricing.estimate_cents(model: model, input_tokens: SAMPLE_INPUT_TOKENS, output_tokens: SAMPLE_OUTPUT_TOKENS)).to_f
  end

  private

  def history_cents
    return @history_cents if defined?(@history_cents)

    calls = CrmAiUsage.where(account_id: @account.id, feature: Crm::Ai::DailyAudit::FEATURE, status: 'ok', created_at: HISTORY.ago..)
    @history_cents = calls.average(:cost_cents)&.to_f if calls.count >= MIN_HISTORY
  end

  # nil without a main AI.
  def model
    @model ||= Crm::Ai::AccountProvider.without_agent(@account).model
  end

  def calls
    @calls ||= Crm::Ai::CallsEstimate.new(@account, @setting)
  end

  # Conversations.
  def expected_per_day
    (recent.distinct.count(:conversation_id) / RECENT_DAYS.to_f).ceil
  end

  # Replies of the last days in the conversations that would be rated.
  def recent
    replies = Message.where(account_id: @account.id, message_type: :outgoing, private: false,
                            sender_type: %w[User AgentBot], created_at: RECENT_DAYS.days.ago..)
    replies = replies.where(inbox_id: @setting.inbox_ids) if @setting.inbox_ids.present?
    replies = replies.where(conversation_id: @account.conversations.where(status: @setting.conversation_statuses).select(:id))
    replies.where(conversation_id: Crm::Ai::CustomerSpeech.messages.where(account_id: @account.id).select(:conversation_id))
  end
end
