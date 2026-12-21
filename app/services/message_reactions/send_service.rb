# The team reacts to a message of the customer, changes the reaction or removes it.
#
# It never goes through the sending of messages: nothing is created in the conversation, which is not reopened,
# answered or reordered. Refused reactions raise MessageReactions::Refused and leave the previous one as it was.
class MessageReactions::SendService
  pattr_initialize [:message!, :user!]

  def react(emoji)
    refuse(:invalid_emoji) unless MessageReactions::Emoji.valid?(emoji)

    deliver(emoji)
  end

  def remove
    deliver(nil)
  end

  private

  def deliver(emoji)
    reason = MessageReactions::Eligibility.new(message: message).refusal
    refuse(reason) if reason
    # A reaction reaches the person too, and whoever is in the blacklist receives nothing.
    raise MessageReactions::Refused, I18n.t('contact_blacklist.errors.message') if ContactBlacklist.blocked?(message.conversation.contact)

    MessageReactions::Recorder.new(message: message, side: :business).send_out(emoji: emoji, user: user) do
      message.inbox.channel.send_reaction(message.conversation.contact_inbox.source_id, message.source_id, emoji)
    end
  end

  def refuse(reason)
    raise MessageReactions::Refused, I18n.t("message_reactions.errors.#{reason}")
  end
end
