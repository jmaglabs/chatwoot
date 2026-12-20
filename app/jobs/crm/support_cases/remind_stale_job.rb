# Every hour: a case that waits for the team (open, not waiting for the customer
# nor for a message on its way) rings the team again after the interval of the
# account, up to its maximum. Any move of the team on the case starts the count
# again (SupportCase#restart_reminders). Accounts set it in Configurações da conta
# (case_reminder_enabled, case_reminder_interval_hours, case_reminder_max).
class Crm::SupportCases::RemindStaleJob < ApplicationJob
  queue_as :scheduled_jobs

  BATCH_LIMIT = 500

  def perform
    candidates.each { |support_case| remind(support_case) }
  end

  private

  def candidates
    SupportCase.open.where(waiting_on: nil)
               .where(reminders_sent: ...Crm::SupportCases::REMINDER_MAX_RANGE.max)
               .where('COALESCE(support_cases.last_reminded_at, support_cases.updated_at) <= ?',
                      Crm::SupportCases::REMINDER_INTERVAL_RANGE.min.hours.ago)
               .includes(conversation: :account).order(:id).limit(BATCH_LIMIT)
  end

  def remind(support_case)
    account = support_case.conversation&.account
    return if account.nil? || !AccountModules.enabled?(account, 'support_cases')

    settings = Crm::SupportCases.reminder_settings(account)
    return unless settings[:enabled]

    support_case.with_lock do
      next unless due?(support_case, settings)

      Crm::SupportCases::NotifyTeamJob.notify(support_case, Crm::SupportCases::NOTIFY_STALE)
      # update_columns: a reminder is not a move of the team (no restart, no alert).
      support_case.update_columns(reminders_sent: support_case.reminders_sent + 1, last_reminded_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def due?(support_case, settings)
    !support_case.resolved_at? && support_case.waiting_on.nil? && support_case.reminders_sent < settings[:max] &&
      support_case.stalled_since <= settings[:interval_hours].hours.ago
  end
end
