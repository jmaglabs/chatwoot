# Reads what is new in a conversation for the memory of its contact, moments after a message
# (Crm::Ai::ContactMemoryReading). The reading says when it must wait; after MAX_TRIES what is new is left
# for the next message.
class Crm::Ai::ContactMemoryJob < ApplicationJob
  queue_as :low

  MAX_TRIES = 5

  def perform(conversation_id, message_id, tries = 1)
    conversation = Conversation.find_by(id: conversation_id)
    return if conversation.nil?

    wait = Crm::Ai::ContactMemoryReading.new(conversation, message_id: message_id).perform
    self.class.set(wait: wait).perform_later(conversation_id, message_id, tries + 1) if wait && tries < MAX_TRIES
  rescue StandardError => e
    # Not raised: another try could pay for the same reading again.
    ChatwootExceptionTracker.new(e, account: conversation&.account).capture_exception
  end
end
