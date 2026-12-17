# Keeps agents and the conversation in sync with a Twilio call: ActionCable push to the inbox members,
# plus the activity line in the conversation ("Ligação recebida · 2:15 · atendida por Ana").
class TwilioVoice::Notifier
  RINGING_EVENT = 'twilio_voice_call.ringing'.freeze
  UPDATED_EVENT = 'twilio_voice_call.updated'.freeze

  def initialize(call)
    @call = call
  end

  def ringing!
    sync_message!
    broadcast(RINGING_EVENT)
  end

  def updated!
    sync_message!
    broadcast(UPDATED_EVENT)
  end

  def log_text
    scope = @call.outbound? ? 'log_outbound' : 'log'
    I18n.with_locale(locale) { I18n.t("twilio_voice_calls.#{scope}.#{@call.status}", **log_params) }
  end

  def locale
    account_locale = @call.account.locale.to_s.tr('-', '_')
    I18n.available_locales.map(&:to_s).include?(account_locale) ? account_locale : I18n.default_locale
  end

  private

  def broadcast(event)
    tokens = recipient_tokens
    return if tokens.blank?

    ActionCableBroadcastJob.perform_later(tokens, event, @call.push_payload)
  end

  # Inbox members and administrators: the ones who can answer or see the call.
  def recipient_tokens
    user_ids = @call.inbox.inbox_members.select(:user_id)
    admin_ids = @call.account.account_users.where(role: :administrator).select(:user_id)
    User.where(id: user_ids).or(User.where(id: admin_ids)).pluck(:pubsub_token).compact
  end

  def sync_message!
    return if @call.conversation.blank?

    message = @call.message
    if message.present?
      message.update!(content: log_text, content_attributes: message.content_attributes.merge(content_attributes))
    else
      message = @call.conversation.messages.create!(
        account_id: @call.account_id, inbox_id: @call.inbox_id, message_type: :activity,
        content: log_text, content_attributes: content_attributes
      )
      @call.update!(message: message)
    end
  end

  def content_attributes
    { 'twilio_voice_call' => { 'id' => @call.id, 'status' => @call.status, 'direction' => @call.direction,
                               'duration_seconds' => @call.duration_seconds, 'has_recording' => @call.recording_sid.present? } }
  end

  def log_params
    { duration: format_duration(@call.duration_seconds), agent: @call.agent&.available_name.presence || '-',
      number: @call.outbound? ? @call.to_number : @call.from_number,
      error: @call.error_message.presence || @call.error_code.to_s }
  end

  def format_duration(seconds)
    seconds = seconds.to_i
    hours, rest = seconds.divmod(3600)
    minutes, secs = rest.divmod(60)
    hours.positive? ? format('%<h>d:%<m>02d:%<s>02d', h: hours, m: minutes, s: secs) : format('%<m>d:%<s>02d', m: minutes, s: secs)
  end
end
