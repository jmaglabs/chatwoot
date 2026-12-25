# Runs every 15 minutes (config/schedule.yml). Queues the daily audit of each
# account that turned it on (and has the CRM AI and the AI agents module on)
# once its local time passes the chosen time of the day. The day is claimed
# before the job is queued, so each day runs once. It also wakes the daily
# readings a deploy cut short.
class Crm::Ai::DailyAuditJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    # A daily reading cut short by a deploy goes on (see Crm::Ai::DailyReadingJob).
    Crm::Ai::DailyReadingJob.resume_stalled
    due_settings.each do |setting|
      account = setting.account
      date = setting.report_date_at(local_time(account))
      next unless claim(setting, date)

      Crm::Ai::DailyAuditAccountJob.perform_later(account.id, date.iso8601)
    end
  end

  private

  def due_settings
    CrmAiAuditSetting.where(enabled: true)
                     .where(account_id: Account.feature_ai_agents.select(:id))
                     .where(account_id: CrmAiSetting.where(enabled: true).select(:account_id))
                     .includes(:account).select { |setting| setting.due_at?(local_time(setting.account)) }
  end

  def local_time(account)
    Time.current.in_time_zone(Crm::Ai::Budget.timezone_for(account))
  end

  def claim(setting, date)
    CrmAiAuditSetting.where(id: setting.id).where('last_run_on IS NULL OR last_run_on < ?', date)
                     .update_all(last_run_on: date, updated_at: Time.current) == 1 # rubocop:disable Rails/SkipsModelValidations
  end
end
