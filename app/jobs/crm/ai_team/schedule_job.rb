# Every hour: answers again the daily questions of the Central de IA whose hour
# has come in the account time zone ("Agendar todo dia às 8h"). Each runs once a
# day, in the chat where it was scheduled (a new one when that chat is gone),
# with the role the person has now. Skipped while the person left the account
# or the module is off.
class Crm::AiTeam::ScheduleJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform(now: Time.current)
    CrmAiTeamSchedule.where(enabled: true).includes(:account, :user, :thread).find_each do |schedule|
      run(schedule, now)
    rescue StandardError => e
      ChatwootExceptionTracker.new(e, account: schedule.account).capture_exception
    end
  end

  private

  def run(schedule, now)
    local = now.in_time_zone(Crm::AiTeam.timezone(schedule.account))
    return unless local.hour == schedule.hour && schedule.last_run_on != local.to_date

    account_user = AccountUser.find_by(account_id: schedule.account_id, user_id: schedule.user_id)
    return unless account_user && AccountModules.enabled?(schedule.account, 'ai_agents')

    schedule.update_columns(last_run_on: local.to_date, updated_at: now) # rubocop:disable Rails/SkipsModelValidations
    thread = schedule.thread || new_thread(schedule)
    Crm::AiTeam::Central.new(account_user).ask(thread, schedule.prompt, agent_kind: schedule.agent_kind)
  end

  def new_thread(schedule)
    CrmAiTeamThread.create!(account: schedule.account, user: schedule.user).tap { |thread| schedule.update!(thread: thread) }
  end
end
