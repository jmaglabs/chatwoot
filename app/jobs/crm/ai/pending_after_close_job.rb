# Reads one resolved conversation (Crm::Ai::PendingAfterClose). Only a provider that asks to
# slow down gets another try; any other failure is reported and not tried again, as the call
# may have been paid already.
class Crm::Ai::PendingAfterCloseJob < ApplicationJob
  queue_as :low

  MAX_TRIES = 3
  SLOW_DOWN = 10.minutes

  def perform(conversation_id, resolved_at, tries = 1)
    conversation = Conversation.find_by(id: conversation_id)
    return if conversation.nil?

    result = Crm::Ai::PendingAfterClose.new(conversation, resolved_at: Time.iso8601(resolved_at)).perform
    return unless result&.error_code.to_s == 'rate_limited' && tries < MAX_TRIES

    self.class.set(wait: SLOW_DOWN).perform_later(conversation_id, resolved_at, tries + 1)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: conversation&.account).capture_exception
  end
end
