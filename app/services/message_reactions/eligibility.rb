# Whether the team can react to a message now, following the rules of the channel.
class MessageReactions::Eligibility
  # WhatsApp does not deliver a reaction to an older message.
  MAX_AGE = 30.days

  pattr_initialize [:message!]

  # Inboxes that can send reactions: the option only shows on their messages.
  def self.inbox?(inbox)
    inbox.channel.try(:supports_reactions?) == true
  end

  # nil when it can; otherwise the key of the reason in message_reactions.errors.
  def refusal
    return :unsupported unless self.class.inbox?(message.inbox)
    return :not_incoming unless message.incoming? && message.source_id.present?
    return :deleted if message.deleted
    return :too_old if message.created_at < MAX_AGE.ago
    # A reaction is a service message: Meta only takes it inside the 24 hours.
    return :window_closed unless message.conversation.can_reply?

    nil
  end
end
