# Opens, shares and closes the video call room of a conversation.
#
#   start!     reuses the open room of the conversation or opens a new one, writes the activity line
#              "Chamada de vídeo iniciada por <agente>" and sends the link when the channel lets us reply
#              (WhatsApp 24h window, Instagram 7 days...). With the window closed nothing is sent:
#              the agent copies the link or uses an approved template.
#   send_link! sends the link again (same rules).
#   finish!    closes the room, changes that line to "Chamada de vídeo encerrada..." and tells both browsers.
class ConversationVideoCalls::RoomService
  pattr_initialize [:conversation!, :user]

  # Someone in the blacklist gets no call and no link.
  def blocked_reason
    ContactBlacklist::CODE if ContactBlacklist.blocked?(conversation.contact)
  end

  def start!
    call = conversation_calls.open_now.order(:id).last
    return [call, false] if call.present?

    call = conversation_calls.create!(account: conversation.account, created_by: user,
                                      expires_at: ConversationVideoCall.link_ttl.from_now)
    write_line!(call) { I18n.t('conversation_video_calls.activity.started', agent: agent_name) }
    ConversationVideoCalls::ExpireJob.set(wait_until: call.expires_at).perform_later(call.id)
    send_link!(call)
    [call, true]
  end

  def send_link!(call)
    return false unless call.usable? && conversation.can_reply?

    text = with_account_locale do
      I18n.t('conversation_video_calls.link_message', link: call.public_url, minutes: call.link_minutes)
    end
    Messages::MessageBuilder.new(user, conversation, { content: text }).perform
    call.update!(link_sent: true)
    true
  rescue StandardError => e
    Rails.logger.warn("[VIDEO_CALL] link not sent call_id=#{call.id}: #{e.class} #{e.message}")
    false
  end

  def finish!(call, reason:)
    closed = call.with_lock do
      next false unless call.live?

      call.update!(status: :ended, ended_at: Time.current, ended_by: user, end_reason: reason)
      true
    end
    return call unless closed

    write_line!(call) { finish_text(call, reason) }
    ActionCable.server.broadcast(VideoCallChannel.stream_name(call), { from: 'server', kind: 'ended' })
    call
  end

  private

  def conversation_calls
    ConversationVideoCall.where(conversation: conversation)
  end

  def finish_text(call, reason)
    detail = if call.guest_joined_at.present?
               I18n.t('conversation_video_calls.activity.duration', duration: format_duration(call.duration_seconds))
             else
               I18n.t('conversation_video_calls.activity.guest_never_joined')
             end
    key = reason == 'expired' ? 'expired' : 'ended'
    I18n.t("conversation_video_calls.activity.#{key}", agent: agent_name, detail: detail)
  end

  # One line per call, as in the WhatsApp and phone calls.
  def write_line!(call, &)
    attributes = { 'conversation_video_call' => { 'id' => call.id, 'display_id' => call.display_id, 'status' => call.status } }
    content = with_account_locale(&)
    return call.message.update!(content: content, content_attributes: call.message.content_attributes.merge(attributes)) if call.message

    message = conversation.messages.create!(account_id: conversation.account_id, inbox_id: conversation.inbox_id,
                                            message_type: :activity, content: content, content_attributes: attributes)
    call.update!(message: message)
  end

  def agent_name
    user&.available_name.presence || '-'
  end

  def format_duration(seconds)
    hours, rest = seconds.to_i.divmod(3600)
    minutes, secs = rest.divmod(60)
    hours.positive? ? format('%<h>d:%<m>02d:%<s>02d', h: hours, m: minutes, s: secs) : format('%<m>d:%<s>02d', m: minutes, s: secs)
  end

  def with_account_locale(&)
    account_locale = conversation.account.locale.to_s.tr('-', '_')
    locale = I18n.available_locales.map(&:to_s).include?(account_locale) ? account_locale : I18n.default_locale
    I18n.with_locale(locale, &)
  end
end
