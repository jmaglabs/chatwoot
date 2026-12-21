# Customer's answer to a call permission request (interactive `call_permission_reply` message).
#
#   { "context": { "id": "wamid.<request>" }, "interactive": { "type": "call_permission_reply",
#     "call_permission_reply": { "response": "accept", "is_permanent": false,
#                                "expiration_timestamp": "1735000000", "response_source": "user_action" } } }
#
# The reply is not something the customer wrote: it becomes a system notice (activity message), so it
# does not count as unread, does not trigger bots, AI agents or "message received" automations, does
# not reopen the conversation and does not open the 24 hour window (Meta lists only messages and
# calls from the customer, and calls the customer accepts). The assignee, the participants and who
# asked for the permission get a notification (Messages::NewMessageNotificationService).
#
# The request message in the conversation is marked accepted/rejected so the "Ligar" panel shows the state.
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

  def self.text(account, message_payload, contact)
    reply = message_payload.dig(:interactive, :call_permission_reply) || {}
    with_account_locale(account) do
      I18n.t("whatsapp_voice_calls.permission.reply.#{text_key(reply)}",
             name: contact.name.presence || contact.phone_number.presence || I18n.t('whatsapp_voice_calls.permission.unnamed_contact'),
             until: expiry_label(reply[:expiration_timestamp], account))
    end
  end

  # Meta also sends an automatic `reject` when it takes the permission back after unanswered calls.
  def self.text_key(reply)
    return reply[:response_source] == 'automatic' ? 'revoked' : 'rejected' if reply[:response] != 'accept'

    reply[:is_permanent].to_s == 'true' ? 'accepted_permanent' : 'accepted_temporary'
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

  # Returns the notice. Its source_id is the reply's id: a webhook Meta sends again finds it and stops.
  def perform
    request = request_message
    notice = create_notice!(request)
    mark_request!(request) if request.present?
    Whatsapp::VoiceCalls::Permission.forget(@conversation.inbox.channel, @conversation.contact_inbox&.source_id)
    notice
  end

  private

  def create_notice!(request)
    attributes = reply_attributes.merge('type' => 'reply', 'request_message_id' => request&.id, 'requested_by_id' => requester_id(request))
    @conversation.messages.create!(
      account_id: @conversation.account_id, inbox_id: @conversation.inbox_id, message_type: :activity,
      content: self.class.text(@conversation.account, @payload, @conversation.contact),
      source_id: @payload[:id].to_s, content_attributes: { ATTRIBUTE => attributes.compact }
    )
  end

  def requester_id(request)
    request.sender_id if request&.sender_type == 'User'
  end

  def mark_request!(request)
    request.with_lock do
      data = request.content_attributes[ATTRIBUTE] || {}
      request.update!(content_attributes: request.content_attributes.merge(ATTRIBUTE => data.merge(reply_attributes)))
    end
  end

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
