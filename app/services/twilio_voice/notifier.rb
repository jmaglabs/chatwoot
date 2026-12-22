# Keeps agents and the conversation in sync with a Twilio call: ActionCable push to the inbox members,
# plus the activity line in the conversation ("Ligação recebida · 2:15 · atendida por Ana").
class TwilioVoice::Notifier
  RINGING_EVENT = 'twilio_voice_call.ringing'.freeze
  UPDATED_EVENT = 'twilio_voice_call.updated'.freeze
  # Outcome of the menu => [log key while the call is live, after it ended].
  MENU_LOG_KEYS = {
    'message' => %w[menu_message_in_progress menu_message_completed],
    'after_hours' => %w[menu_after_hours_in_progress menu_after_hours],
    'forwarding' => %w[menu_forwarding menu_forward_missed],
    'forward_missed' => %w[menu_forwarding menu_forward_missed],
    'forwarded' => %w[menu_forwarding menu_forwarded]
  }.freeze

  def initialize(call)
    @call = call
  end

  # A key of the menu for a team or one person rings only them (TwilioVoiceCall#ring_user_ids).
  def ringing!
    sync_message!
    ids = @call.ring_user_ids
    broadcast(RINGING_EVENT, ids ? User.where(id: ids).pluck(:pubsub_token).compact : recipient_tokens)
  end

  # A received call that ended without an answer also leaves a notice for the inbox members.
  def updated!
    sync_message!
    broadcast(UPDATED_EVENT)
    TwilioVoice::MissedCallNoticeJob.perform_later(@call.id) if @call.missed_notice_due?
  end

  # Only the browser of the agent who receives the transfer rings; the others just see the update.
  def transfer_ringing!
    updated!
    broadcast(RINGING_EVENT, User.where(id: @call.expected_agent_id).pluck(:pubsub_token).compact)
  end

  def log_text
    I18n.with_locale(locale) { @call.transfer.present? ? transfer_text : status_text }
  end

  def locale
    account_locale = @call.account.locale.to_s.tr('-', '_')
    I18n.available_locales.map(&:to_s).include?(account_locale) ? account_locale : I18n.default_locale
  end

  private

  def status_text
    scope = @call.outbound? ? 'log_outbound' : 'log'
    names = handoffs.map { |handoff| agent_name(handoff['to']) }
    text = menu_text || ai_text || I18n.t("twilio_voice_calls.#{scope}.#{@call.status}", **log_params)
    text = "#{text} · #{I18n.t('twilio_voice_calls.transferred', agents: names.join(', '))}" if names.any?
    choice = @call.menu_choice_text
    choice ? "#{text} · #{I18n.t('twilio_voice_calls.menu.chose', choice: choice)}" : text
  end

  # "Menu de atendimento": still choosing, answered by a message of the menu, the after-hours message, a message left
  # in the voicemail, or a forward to an external number.
  def menu_text
    key = menu_log_key
    I18n.t("twilio_voice_calls.log.#{key}", **log_params) if key
  end

  def menu_log_key
    return 'menu_choosing' if @call.in_menu?

    outcome = @call.details.dig('menu', 'outcome')
    return voicemail_log_key if outcome == 'voicemail'

    live, ended = MENU_LOG_KEYS[outcome]
    @call.live? ? live : ended
  end

  def voicemail_log_key
    return 'menu_voicemail_in_progress' if @call.live?

    voicemail_seconds.positive? || @call.recording_sids.any? ? 'menu_voicemail_left' : 'menu_voicemail_missed'
  end

  def voicemail_seconds
    @call.details.dig('menu', 'voicemail_seconds').to_i.nonzero? || @call.recording_duration.to_i
  end

  # Answered by the AI with no agent: "Ligação em andamento · atendida pela IA (Sofia)"; a transfer nobody answered
  # that went back to the AI (TwilioVoice::Ai::Message): "Ligação perdida · recado anotado pela IA (Sofia)".
  def ai_text
    key = ai_log_key
    I18n.t("twilio_voice_calls.log.#{key}", **log_params, ai: @call.details.dig('ai', 'agent_name').presence || '-') if key
  end

  def ai_log_key
    if @call.ai_message?
      return 'ai_message_in_progress' if @call.in_progress?

      'ai_message_missed' if @call.missed? && @call.details.dig('ai', 'message_taken')
    elsif @call.answered_by_ai? && %w[in_progress completed].include?(@call.status)
      "ai_#{@call.status}"
    end
  end

  def transfer_text
    transfer = @call.transfer
    key = 'transferring'
    key = transfer['declined'] ? 'returning_declined' : 'returning' if transfer['returned']
    I18n.t("twilio_voice_calls.#{key}", from: agent_name(transfer['from']), to: agent_name(transfer['to']))
  end

  def handoffs
    @call.details['handoffs'] || []
  end

  def agent_name(user_id)
    User.find_by(id: user_id)&.available_name.presence || '-'
  end

  def broadcast(event, tokens = recipient_tokens)
    return if tokens.blank?

    ActionCableBroadcastJob.perform_later(tokens, event, @call.push_payload)
  end

  # Inbox members and administrators: the ones who can answer or see the call, less who cannot open
  # its conversation (Conversations::RoleScope).
  def recipient_tokens
    people = [@call.agent_id, @call.expected_agent_id]
    return Conversations::Audience.new(@call.conversation, include_ids: people).tokens if @call.conversation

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
    { 'twilio_voice_call' => { 'id' => @call.id, 'display_id' => @call.display_id, 'status' => @call.status,
                               'direction' => @call.direction, 'duration_seconds' => @call.duration_seconds,
                               'has_recording' => @call.recording_sid.present?, 'recording_parts' => @call.recording_sids.size } }
  end

  def log_params
    { duration: format_duration(@call.duration_seconds), agent: agent_name(handoffs.first&.dig('from') || @call.agent_id),
      number: @call.outbound? ? @call.to_number : @call.from_number,
      error: @call.error_message.presence || @call.error_code.to_s,
      forward: @call.details.dig('menu', 'forward_number').presence || '-', voicemail: format_duration(voicemail_seconds) }
  end

  def format_duration(seconds)
    seconds = seconds.to_i
    hours, rest = seconds.divmod(3600)
    minutes, secs = rest.divmod(60)
    hours.positive? ? format('%<h>d:%<m>02d:%<s>02d', h: hours, m: minutes, s: secs) : format('%<m>d:%<s>02d', m: minutes, s: secs)
  end
end
