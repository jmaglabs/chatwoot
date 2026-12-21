# A reaction that comes in the webhook of any channel, already read by the code of that channel.
#
# A reaction is never a message: it creates no contact or conversation, reopens nothing and does not count as
# an answer of the customer. One to a message this installation does not have is ignored.
class MessageReactions::IncomingService
  pattr_initialize [:message, :side!]

  # The echo of a reaction sent from here comes back in some channels: this marks it as already seen.
  def self.own!(message, source_id)
    lock(message, source_id).acquire! if source_id.present?
  end

  # The same id can be in two inboxes, when both ends of the conversation are here.
  def self.lock(message, source_id)
    Whatsapp::MessageDedupLock.new("reaction:#{message.inbox_id}:#{source_id}")
  end

  # emoji nil or blank: the reaction was removed.
  def perform(emoji:, source_id:, reacted_at:)
    return if message.nil? || message.conversation.contact.blocked?
    return if emoji.present? && !MessageReactions::Emoji.valid?(emoji)

    # A repeated webhook of a reaction already changed in the same second would bring it back.
    lock = self.class.lock(message, source_id)
    return unless lock.acquire!

    begin
      MessageReactions::Recorder.new(message: message, side: side)
                                .received(emoji: MessageReactions::Emoji.colored(emoji.presence), source_id: source_id, reacted_at: reacted_at)
    rescue StandardError
      lock.release!
      raise
    end
  end
end
