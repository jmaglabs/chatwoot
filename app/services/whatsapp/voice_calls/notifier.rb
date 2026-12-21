# Keeps agents and the conversation in sync with a call: ActionCable push to the inbox members
# and administrators,
# plus the activity line in the conversation ("Ligação recebida · 2:15").
class Whatsapp::VoiceCalls::Notifier
  RINGING_EVENT = 'whatsapp_voice_call.ringing'.freeze
  UPDATED_EVENT = 'whatsapp_voice_call.updated'.freeze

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

  # The recording or the transcript changed: only the line in the conversation shows it.
  def captures_updated!
    sync_message!
  end

  def log_text
    scope = @call.outbound? ? 'log_outbound' : 'log'
    I18n.with_locale(locale) { I18n.t("whatsapp_voice_calls.#{scope}.#{@call.status}", **log_params) }
  end

  private

  def broadcast(event)
    tokens = recipient_tokens
    return if tokens.blank?

    ActionCableBroadcastJob.perform_later(tokens, event, @call.push_payload)
  end

  # Inbox members and administrators: the ones who can answer (User#assigned_inboxes). An inbox without
  # agents still rings for the administrators; everyone else sees the log line in the conversation.
  # It does not ring for who cannot open the conversation of the call (Conversations::RoleScope).
  def recipient_tokens
    return Conversations::Audience.new(@call.conversation, include_ids: [@call.agent_id]).tokens if @call.conversation

    member_ids = @call.inbox.inbox_members.select(:user_id)
    admin_ids = @call.account.account_users.where(role: :administrator).select(:user_id)
    User.where(id: member_ids).or(User.where(id: admin_ids)).pluck(:pubsub_token).compact
  end

  # Locked: the recording and the transcript arrive at any moment, each in its own job, and write on the same line.
  def sync_message!
    @call.with_lock { write_message! }
  end

  def write_message!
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
    { 'whatsapp_voice_call' => { 'id' => @call.id, 'display_id' => @call.display_id, 'status' => @call.status,
                                 'direction' => @call.direction, 'duration_seconds' => @call.duration_seconds,
                                 **@call.missing_captures, **@call.capture_states } }
  end

  def log_params
    { duration: format_duration(@call.duration_seconds), agent: @call.agent&.available_name.presence || '-',
      error: @call.error_message.presence || @call.error_code.to_s }
  end

  def format_duration(seconds)
    seconds = seconds.to_i
    hours, rest = seconds.divmod(3600)
    minutes, secs = rest.divmod(60)
    hours.positive? ? format('%<h>d:%<m>02d:%<s>02d', h: hours, m: minutes, s: secs) : format('%<m>d:%<s>02d', m: minutes, s: secs)
  end

  def locale
    account_locale = @call.account.locale.to_s.tr('-', '_')
    I18n.available_locales.map(&:to_s).include?(account_locale) ? account_locale : I18n.default_locale
  end
end
