class ConversationReminders::NotifyJob < ApplicationJob
  queue_as :medium

  def perform(reminder_id)
    reminder = ConversationReminder.find_by(id: reminder_id)
    return unless reminder

    reminder.with_lock do
      return unless reminder.scheduled? && reminder.remind_at <= Time.current
      return cancel!(reminder, 'customer_replied') if cancels_for_reply?(reminder)
      return cancel!(reminder, 'no_access') unless target_can_see_conversation?(reminder)

      notify!(reminder)
    end
  end

  private

  def cancels_for_reply?(reminder)
    return false unless reminder.cancel_on_reply?

    reminder.conversation.messages.incoming.exists?(['messages.created_at > ?', reminder.armed_at])
  end

  def target_can_see_conversation?(reminder)
    return false unless reminder.user.instance_of?(User)

    account_user = AccountUser.find_by(account_id: reminder.account_id, user_id: reminder.user_id)
    return false if account_user.blank?

    ConversationPolicy.new(
      { user: reminder.user, account: reminder.account, account_user: account_user },
      reminder.conversation
    ).show?
  end

  def cancel!(reminder, reason)
    reminder.update!(status: :cancelled, cancelled_reason: reason)
    nil
  end

  def notify!(reminder)
    notification = NotificationBuilder.new(
      notification_type: 'conversation_reminder',
      user: reminder.user,
      account: reminder.account,
      primary_actor: reminder.conversation,
      secondary_actor: reminder
    ).perform
    return unless notification

    reminder.update!(status: :notified, notified_at: Time.current)
  end
end
