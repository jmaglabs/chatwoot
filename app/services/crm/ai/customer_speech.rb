# Whether the customer wrote in a conversation (a photo or an audio counts). One of
# only the company has no service to rate: the audit does not call the AI for it.
module Crm::Ai::CustomerSpeech
  module_function

  # during: a range of time (nil: ever).
  def in?(conversation, during = nil)
    scope = messages.where(conversation_id: conversation.id)
    scope = scope.where(created_at: during) if during
    scope.exists?
  end

  # Of a relation of conversations, the ones where the customer wrote.
  def with(conversations)
    conversations.where(messages.where('messages.conversation_id = conversations.id').arel.exists)
  end

  def without(conversations)
    conversations.where.not(messages.where('messages.conversation_id = conversations.id').arel.exists)
  end

  def messages
    Message.unscoped.where(message_type: :incoming, private: false)
  end
end
