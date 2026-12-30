module ConversationMessageActivity
  extend ActiveSupport::Concern

  # When the newest public message was sent: the clock of the AI readings, which
  # an action on the conversation (status, labels, notes) must not move.
  MESSAGE_TIME_SQL = 'COALESCE(conversations.last_message_at, conversations.created_at)'.freeze

  class_methods do
    def message_time
      Arel::Nodes::NamedFunction.new('COALESCE', [arel_table[:last_message_at], arel_table[:created_at]])
    end

    def with_message_time_in(range)
      where(message_time.between(range))
    end

    def newest_message_first
      reorder(message_time.desc, arel_table[:id].desc)
    end

    def sort_on_last_message_at(sort_direction)
      timestamp = arel_table[:last_message_at]
      order(timestamp.public_send(sort_direction).nulls_last, display_id: sort_direction)
    end

    def with_last_message_before(timestamp)
      column = arel_table[:last_message_at]
      where(column.eq(nil).or(column.lt(timestamp)))
    end

    def advance_last_message_at(conversation_id, timestamp)
      where(id: conversation_id).with_last_message_before(timestamp).update_all(last_message_at: timestamp) # rubocop:disable Rails/SkipsModelValidations
    end

    # No message of any kind since the time: also holds off the auto-resolve for
    # the notes and events written while they did not move last_activity_at.
    def without_messages_since(timestamp)
      messages = Message.unscoped.where('messages.conversation_id = conversations.id AND messages.created_at >= ?', timestamp)
      where.not(messages.arel.exists)
    end
  end

  def message_time
    last_message_at || created_at
  end

  # Called inside the message INSERT transaction. Every message moves
  # last_activity_at, so what is done on a conversation (status, priority,
  # assignee, team, labels, private note) brings it up in the list. Only a real
  # message (incoming, public outgoing or template) moves last_message_at. It
  # writes both clocks in one UPDATE, which also updates the instance used in
  # broadcasts.
  def record_message_activity!(message)
    return advance_last_activity!(message.created_at) unless message.public_chat_message?

    activity = { last_activity_at: message.created_at, updated_at: Time.current }
    earlier = self.class.where(account_id: account_id).with_last_message_before(message.created_at)
    advanced = earlier.scoping(all_queries: true) do
      update_columns(activity.merge(last_message_at: message.created_at)) # rubocop:disable Rails/SkipsModelValidations
    end
    return if advanced

    update_columns(activity) # rubocop:disable Rails/SkipsModelValidations
    # A failed conditional update still assigns its arguments in memory. Read the
    # winning timestamp before broadcasting an out-of-order public message.
    reload
  end

  private

  # Forward only: an old-dated note or event must not send the conversation back
  # down the list.
  def advance_last_activity!(timestamp)
    not_newer = self.class.where(account_id: account_id).where(self.class.arel_table[:last_activity_at].lteq(timestamp))
    advanced = not_newer.scoping(all_queries: true) do
      update_columns(last_activity_at: timestamp, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    end
    return if advanced

    update_columns(updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    reload
  end
end
