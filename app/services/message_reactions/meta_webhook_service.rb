# The reactions of the customer in the webhooks of Instagram and Messenger, which have the same shape.
# https://developers.facebook.com/docs/messenger-platform/reference/webhook-events/message-reactions
# https://developers.facebook.com/docs/instagram-platform/webhooks/examples
class MessageReactions::MetaWebhookService
  pattr_initialize [:channel!, :messaging!]

  def perform
    # Meta names a few reactions without the emoji of some of them; there is nothing to show for those.
    return if reaction[:mid].blank? || (!removed? && reaction[:emoji].blank?)

    MessageReactions::IncomingService.new(message: message, side: :customer).perform(
      emoji: (reaction[:emoji] unless removed?),
      source_id: source_id,
      reacted_at: Time.zone.at(messaging[:timestamp].to_i / 1000)
    )
  end

  private

  def reaction
    messaging[:reaction]
  end

  # These reactions have no id of their own.
  def source_id
    [reaction[:mid], messaging[:timestamp], reaction[:action]].join(':')
  end

  def removed?
    reaction[:action] == 'unreact'
  end

  def message
    return channel.find_message_by_source_id(reaction[:mid]) if channel.respond_to?(:find_message_by_source_id)

    channel.inbox.messages.where(source_id: reaction[:mid]).min_by(&:id)
  end
end
