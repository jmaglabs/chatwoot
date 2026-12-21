# The team reacts to a message of the customer, changes the reaction or removes it.
#
# It never goes through the sending of messages: nothing is created in the conversation, which is not reopened,
# answered or reordered. Refused reactions raise MessageReactions::Refused and leave the previous one as it was.
class MessageReactions::SendService
  pattr_initialize [:message!, :user!]

  def react(emoji)
    refuse(:invalid_emoji) unless MessageReactions::Emoji.valid?(emoji)
    refuse(:emoji_not_taken) unless eligibility.takes?(emoji)

    deliver(emoji)
  end

  def remove
    deliver(nil)
  end

  private

  def deliver(emoji)
    reason = eligibility.refusal
    refuse(reason) if reason
    # A reaction reaches the person too, and whoever is in the blacklist receives nothing.
    raise MessageReactions::Refused, I18n.t('contact_blacklist.errors.message') if ContactBlacklist.blocked?(message.conversation.contact)

    MessageReactions::Recorder.new(message: message, side: :business).send_out(emoji: emoji, user: user, status: status) do
      channel.send_reaction(message.conversation.contact_inbox.source_id, message.source_id, emoji)
             .tap { |source_id| MessageReactions::IncomingService.own!(message, source_id) }
    end
  end

  # Only some channels say later whether the reaction was sent. In the others, taking it is all there is to know.
  def status
    channel.try(:reaction_status_by_webhook?) ? :pending : :sent
  end

  def channel
    message.inbox.channel
  end

  def eligibility
    @eligibility ||= MessageReactions::Eligibility.new(message: message)
  end

  def refuse(reason)
    raise MessageReactions::Refused, I18n.t("message_reactions.errors.#{reason}", days: eligibility.max_age&.in_days.to_i)
  end
end
