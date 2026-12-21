# What the account webhooks subscribed to message_reaction_updated get.
#
# change is the snapshot the recorder took, so quick changes in a row are told one by one.
class MessageReactions::WebhookPayload
  EVENT = 'message_reaction_updated'.freeze

  pattr_initialize [:message!, :change!]

  def perform
    change.slice('action', 'emoji', 'previous_emoji', 'status', 'error', 'source_id', 'reacted_at').symbolize_keys.merge(
      event: EVENT,
      reacted_by: reacted_by,
      message: message_data,
      conversation: message.conversation.webhook_data,
      inbox: message.inbox.webhook_data,
      account: message.account.webhook_data
    )
  end

  private

  # external: the company reacted outside of here, in the app of the channel.
  def reacted_by
    if change['side'] == 'customer'
      contact = message.conversation.contact
      return { type: 'contact', id: contact.id, name: contact.name }
    end

    user = User.find_by(id: change['user_id'])
    user ? { type: 'user', id: user.id, name: user.available_name } : { type: 'external', id: nil, name: nil }
  end

  def message_data
    { id: message.id, content: message.webhook_content, content_type: message.content_type, message_type: message.message_type,
      source_id: message.source_id, created_at: message.created_at }
  end
end
