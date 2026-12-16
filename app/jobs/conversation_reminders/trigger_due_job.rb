class ConversationReminders::TriggerDueJob < ApplicationJob
  queue_as :scheduled_jobs

  BATCH_LIMIT = 500

  def perform
    due = ConversationReminder.scheduled.where(remind_at: ..Time.current)
    due = due.order(:remind_at, :id).limit(BATCH_LIMIT)
    due.each { |reminder| ConversationReminders::NotifyJob.perform_later(reminder.id) }
  end
end
