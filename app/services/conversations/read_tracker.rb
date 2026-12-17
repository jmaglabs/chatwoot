# Records that an agent opened a conversation, for "Lida por colaboradores" in
# the message details. Writes one row only when the conversation has a message
# newer than this agent's last recorded read, so reopening the same
# conversation adds nothing.
#
# Best effort: an error is logged and never stops the conversation from opening.
class Conversations::ReadTracker
  def initialize(conversation:, user:)
    @conversation = conversation
    @user = user
  end

  def perform
    return unless user.is_a?(User)
    return unless something_new?

    ConversationRead.create!(account_id: conversation.account_id, conversation_id: conversation.id, user_id: user.id,
                             read_at: Time.current)
  rescue StandardError => e
    Rails.logger.error("[Conversations::ReadTracker] conversation #{conversation&.id}: #{e.class} #{e.message}")
  end

  private

  attr_reader :conversation, :user

  def something_new?
    latest_message_at = conversation.messages.where.not(message_type: :activity).reorder(created_at: :desc).pick(:created_at)
    return false if latest_message_at.blank?

    last_read_at = ConversationRead.where(conversation_id: conversation.id, user_id: user.id).maximum(:read_at)
    last_read_at.blank? || last_read_at < latest_message_at
  end
end
