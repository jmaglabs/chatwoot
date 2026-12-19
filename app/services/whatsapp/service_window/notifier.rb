# Tells the open screens that the window changed. An event of its own: conversation.updated would also start the
# automations and the webhooks of the account, and nothing in the conversation itself changed.
class Whatsapp::ServiceWindow::Notifier
  include Events::Types

  # The window is the same for all conversations of the customer with the number; the old ones nobody has open.
  CONVERSATIONS_LIMIT = 20

  def initialize(conversation)
    @conversation = conversation
  end

  def perform
    ActiveRecord.after_all_transactions_commit { broadcast }
  end

  private

  def broadcast
    tokens = (@conversation.inbox.members.pluck(:pubsub_token) + @conversation.account.administrators.pluck(:pubsub_token)).uniq
    return if tokens.blank?

    ActionCableBroadcastJob.perform_later(tokens, CONVERSATION_MESSAGING_WINDOW_UPDATED, payload)
  end

  def payload
    state = Whatsapp::ServiceWindow::State.new(@conversation)
    { account_id: @conversation.account_id, conversation_ids: conversation_ids, can_reply: state.open?, messaging_window: state.payload }
  end

  def conversation_ids
    ids = @conversation.contact_inbox.conversations.order(last_activity_at: :desc).limit(CONVERSATIONS_LIMIT).pluck(:display_id)
    ids | [@conversation.display_id]
  end
end
