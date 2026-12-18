# Opens for the team the conversations that waited for an AI agent or a bot in
# an inbox where nothing answers on its own any more. Without this they stay
# pending, out of the team's list. Safe to run more than once.
class Inboxes::ReleaseBotConversationsJob < ApplicationJob
  queue_as :medium

  # Time to swap one agent or bot for another before the conversations move.
  SWAP_WINDOW = 5.minutes

  def self.schedule(inbox_id)
    set(wait: SWAP_WINDOW).perform_later(inbox_id)
  end

  def perform(inbox_id)
    inbox = Inbox.find_by(id: inbox_id)
    return if inbox.nil? || inbox.answers_automatically?

    # A pending conversation with a person assigned was left like that by the team.
    inbox.conversations.pending.where(assignee_id: nil).find_each { |conversation| release(conversation) }
  end

  private

  # No handoff event: it would alert every member once per conversation.
  def release(conversation)
    conversation.with_lock do
      conversation.bot_handoff!(dispatch_event: false) if conversation.assignee_id.nil?
    end
  rescue ActiveRecord::RecordInvalid => e
    # One conversation with old invalid data must not hold back the others.
    ChatwootExceptionTracker.new(e, account: conversation.account).capture_exception
  end
end
