# What a conversation payload shows from the conversation's messages.
class Conversations::MessageSummary
  # include_private: false for external bots of an account that keeps private
  # notes from them (Account#bots_can_read_private_notes?).
  def initialize(conversation, include_private: true)
    @conversation = conversation
    @include_private = include_private
  end

  # The summary a conversation payload uses for the requester: external bots
  # (AgentBot token) do not see private notes when the account turned it off.
  def self.for(conversation, viewer)
    return conversation.message_summary unless viewer.is_a?(AgentBot) && !conversation.account.bots_can_read_private_notes?

    new(conversation, include_private: false)
  end

  # The dashboard seeds the message thread from this message and then paginates BACKWARD
  # by id (before: messages[0].id), so the seed has to be the latest message. An auto-resolve
  # can create the input_csat survey and activity messages in the same second. With an activity
  # as the seed, the thread would never load a survey with a higher id.
  def last_message
    messages.includes([{ attachments: [{ file_attachment: [:blob] }] }]).latest_first.first
  end

  def last_non_activity_message
    messages.non_activity_messages.first
  end

  def unread_count
    @conversation.unread_incoming_messages.count
  end

  private

  def messages
    scope = @conversation.messages.where(account_id: @conversation.account_id)
    @include_private ? scope : scope.where(private: false)
  end
end
