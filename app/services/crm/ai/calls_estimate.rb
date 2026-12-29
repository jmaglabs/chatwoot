# The part of the calls in the cost of the daily reading (Crm::Ai::AuditEstimate and
# Crm::Ai::DailyReadingEstimate): how many calls a day have something to rate (Crm::Ai::CallText), as the
# average of the last DAYS, and what it costs to transcribe the ones with only a recording. The others are
# free to turn into text: WhatsApp sends the transcript, and the AI that answers a phone call writes what
# was said. In US dollar cents, an estimate only.
class Crm::Ai::CallsEstimate
  DAYS = 7
  AI_CALL = "twilio_voice_calls.details->'ai'->>'started_at' IS NOT NULL AND twilio_voice_calls.details->'ai'->>'handed_off_at' IS NULL".freeze

  def initialize(account, setting = CrmAiAuditSetting.for(account))
    @account = account
    @setting = setting
  end

  def per_day
    @per_day ||= ((with_text.sum(&:count) + recorded.sum(&:count)) / DAYS.to_f).ceil
  end

  def audio_daily_cents
    seconds = recorded.sum { |calls| calls.sum(:duration_seconds) } / DAYS.to_f
    Crm::Ai::Pricing.audio_cost_cents(model: Crm::Ai::Transcriber::OPENAI_MODEL, seconds: seconds, input_tokens: 0, output_tokens: 0).to_f
  end

  private

  def with_text
    [(whatsapp.where("details->'transcript'->>'status' = 'ready'") if people?),
     (phone.where(agent_id: nil, direction: 'inbound').where(AI_CALL) if ai?)].compact
  end

  def recorded
    return [] unless people?

    [whatsapp.where("details->'recording'->>'status' = 'ready'").where("details->'transcript'->>'status' IS DISTINCT FROM 'ready'"),
     phone.where.not(agent_id: nil).where(id: recorded_phone_calls)]
  end

  def recorded_phone_calls
    ActiveStorage::Attachment.where(record_type: TwilioVoiceCall.name, name: 'recordings').select(:record_id)
  end

  def people?
    @setting.include_calls? && @setting.rates_humans?
  end

  def ai?
    @setting.include_calls? && @setting.rates_ai?
  end

  def whatsapp
    recent(WhatsappVoiceCall)
  end

  def phone
    recent(TwilioVoiceCall)
  end

  def recent(model)
    calls = model.where(account_id: @account.id, created_at: DAYS.days.ago..).where.not(status: model::LIVE_STATUSES)
    @setting.inbox_ids.present? ? calls.where(inbox_id: @setting.inbox_ids) : calls
  end
end
