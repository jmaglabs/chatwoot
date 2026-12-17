# Customer's answer to a call permission request (interactive `call_permission_reply` message).
#
#   { "context": { "id": "wamid.<request>" }, "interactive": { "type": "call_permission_reply",
#     "call_permission_reply": { "response": "accept", "is_permanent": false,
#                                "expiration_timestamp": "1735000000", "response_source": "user_action" } } }
#
# The reply becomes an incoming message with a readable text, and the request message in the
# conversation is marked accepted/rejected so the "Ligar" panel shows the state.
class Whatsapp::VoiceCalls::PermissionReply
  ATTRIBUTE = 'whatsapp_call_permission'.freeze

  def self.reply?(message_payload)
    message_payload&.dig(:interactive, :type) == 'call_permission_reply'
  end

  # Latest permission request sent in the conversations of this contact in the inbox.
  def self.last_request(conversation)
    Message.outgoing.where(conversation_id: conversation.contact_inbox&.conversations&.select(:id) || conversation.id)
           .where("(content_attributes #>> '{}')::jsonb -> ? ->> 'type' = 'request'", ATTRIBUTE)
           .order(created_at: :desc, id: :desc).first
  end

  def self.text(account, message_payload)
    reply = message_payload.dig(:interactive, :call_permission_reply) || {}
    key = if reply[:response] != 'accept' then 'rejected'
          elsif reply[:is_permanent].to_s == 'true' then 'accepted_permanent'
          else
            'accepted_temporary'
          end
    with_account_locale(account) do
      I18n.t("whatsapp_voice_calls.permission.reply.#{key}", until: expiry_label(reply[:expiration_timestamp], account))
    end
  end

  def self.with_account_locale(account, &)
    locale = account.locale.to_s.tr('-', '_')
    locale = I18n.default_locale unless I18n.available_locales.map(&:to_s).include?(locale)
    I18n.with_locale(locale, &)
  end

  def self.expiry_label(timestamp, account)
    return '-' if timestamp.blank?

    zone = ActiveSupport::TimeZone[account.try(:reporting_timezone).presence || 'America/Sao_Paulo'] || Time.zone
    Time.zone.at(timestamp.to_i).in_time_zone(zone).strftime('%d/%m %H:%M')
  end

  def initialize(conversation:, message_payload:)
    @conversation = conversation
    @payload = message_payload
  end

  def perform
    request = request_message
    return if request.blank?

    request.with_lock do
      data = request.content_attributes[ATTRIBUTE] || {}
      request.update!(content_attributes: request.content_attributes.merge(ATTRIBUTE => data.merge(reply_attributes)))
    end
    request
  end

  private

  def reply
    @reply ||= @payload.dig(:interactive, :call_permission_reply) || {}
  end

  def reply_attributes
    {
      'state' => reply[:response] == 'accept' ? 'accepted' : 'rejected',
      'responded_at' => (@payload[:timestamp].presence || Time.zone.now).to_i,
      'expires_at' => reply[:expiration_timestamp].presence&.to_i,
      'permanent' => reply[:is_permanent].to_s == 'true',
      'response_source' => reply[:response_source],
      'response_source_id' => @payload[:id]
    }
  end

  def request_message
    context_id = @payload.dig(:context, :id)
    scope = Message.outgoing.where(inbox_id: @conversation.inbox_id)
    by_context = scope.find_by(source_id: context_id) if context_id.present?
    return by_context if by_context&.content_attributes&.dig(ATTRIBUTE, 'type') == 'request'

    self.class.last_request(@conversation)
  end
end
