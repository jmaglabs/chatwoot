# Whether the team can react to a message now, following the rules of the channel.
class MessageReactions::Eligibility
  pattr_initialize [:message!]

  # Inboxes that can send reactions: the option only shows on their messages.
  def self.inbox?(inbox)
    inbox.channel.try(:supports_reactions?) == true
  end

  # What the inbox accepts, for the screen. nil: no limit.
  def self.limits(inbox)
    return unless inbox?(inbox)

    { max_age_days: inbox.channel.try(:reaction_max_age)&.in_days&.to_i, emojis: emojis(inbox) }
  end

  def self.emojis(inbox)
    inbox.channel.try(:reaction_emojis)&.map { |emoji| MessageReactions::Emoji.colored(emoji) }
  end

  # nil when it can; otherwise the key of the reason in message_reactions.errors.
  def refusal
    return :unsupported unless supported?
    return :not_incoming unless message.incoming? && message.source_id.present?
    return :deleted if message.deleted
    return :too_old if too_old?
    # For Meta a reaction is a message like any other: only inside the 24 hours. The other channels have no window.
    return :window_closed unless message.conversation.can_reply?

    nil
  end

  def takes?(emoji)
    emojis = self.class.emojis(message.inbox)
    emojis.nil? || emojis.include?(MessageReactions::Emoji.colored(emoji))
  end

  def max_age
    message.inbox.channel.try(:reaction_max_age)
  end

  private

  def supported?
    self.class.inbox?(message.inbox) && !telegram_business?
  end

  def too_old?
    max_age.present? && message.created_at < max_age.ago
  end

  # The bot answers in the name of a person there, and Telegram has no reactions for that.
  def telegram_business?
    message.conversation.additional_attributes.to_h['business_connection_id'].present?
  end
end
