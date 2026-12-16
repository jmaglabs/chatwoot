# Applies WAHA "message.edited" and "message.revoked" events to the Chatwoot copy of the message,
# whether it came from the contact or was typed on the linked phone. Only the author can change a
# message: an edit or a deletion from the contact never touches our outgoing messages.
class Whatsapp::Waha::MessageUpdateService
  LOOKBACK = 30.days

  attr_reader :channel, :event

  def initialize(channel:, event:)
    @channel = channel
    @event = event
    @inbox = channel.inbox
  end

  def perform
    case event['event']
    when 'message.edited' then apply_edit
    when 'message.revoked' then apply_revoke
    end
  end

  private

  def payload
    @payload ||= event['payload'].is_a?(Hash) ? event['payload'] : {}
  end

  def apply_edit
    message = target_message(payload['editedMessageId'], from_me: payload['fromMe'] == true)
    body = payload['body'].to_s
    return if message.blank? || body.blank? || message.content == body || message.content_attributes['deleted']

    message.update!(content: body, content_attributes: message.content_attributes.merge('is_edited' => true, 'previous_content' => message.content))
  end

  # Same result as a deletion in the dashboard (Api::V1::Accounts::Conversations::MessagesController#destroy).
  def apply_revoke
    after = payload['after'].is_a?(Hash) ? payload['after'] : {}
    message = target_message(payload['revokedMessageId'], from_me: after['fromMe'] == true)
    return if message.blank? || message.content_attributes['deleted']

    ActiveRecord::Base.transaction do
      message.update!(content: I18n.t('conversations.messages.deleted'), content_type: :text,
                      content_attributes: message.content_attributes.slice('forwarded_message_id', 'external_echo').merge(deleted: true))
      message.attachments.destroy_all
    end
  end

  def target_message(id, from_me:)
    return if id.blank?

    scope = @inbox.messages.where(message_type: from_me ? :outgoing : :incoming, created_at: LOOKBACK.ago..)
    scope.find_by(source_id: id.to_s) || Whatsapp::Waha::ChatId.last_by_short_id(scope, id)
  end
end
