# Every hour: runs the routines whose time has come in the account time zone and
# gives up on deliveries lost by a restart (a person may ask them again).
class Crm::AiAgents::RoutineJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform(now: Time.current)
    CrmAiDelivery.stuck(now).find_each { |delivery| delivery.fail!('interrupted') }
    CrmAiRoutine.where(enabled: true).includes(:account, :agent, :user).find_each do |routine|
      run(routine, now)
    rescue StandardError => e
      routine.update_columns(last_error: 'internal') # rubocop:disable Rails/SkipsModelValidations
      ChatwootExceptionTracker.new(e, account: routine.account).capture_exception
    end
  end

  private

  def run(routine, now)
    local = now.in_time_zone(Crm::AiTeam.timezone(routine.account))
    return unless routine.due?(local) && AccountModules.enabled?(routine.account, 'ai_agents')
    return unless routine.claim!(local.to_date)

    error = routine.general? ? ask_general_agent(routine) : hand_out(routine, now)
    routine.update_columns(last_error: error) if error # rubocop:disable Rails/SkipsModelValidations
  end

  # nil, or why nothing was handed out. It runs only while who saved it still
  # manages the AI agents.
  def hand_out(routine, now)
    return 'saver_gone' unless saver(routine)&.allowed?('ai_agent_manage')

    CrmAiDelivery.with_automatic_left(routine.account, now: now) do |left|
      next 'daily_limit' if left.zero?

      CrmAiDelivery.hand_out!(routine.agent, title: routine.title, request: routine.request, user: routine.user, routine: routine,
                                             automatic: true)
      nil
    end
  end

  def saver(routine)
    AccountUser.find_by(account_id: routine.account_id, user_id: routine.user_id)
  end

  # As the person who saved the routine, in a chat of the Central de IA: the plan
  # waits there and in "Precisa de você", or runs alone, as the autonomy says.
  def ask_general_agent(routine)
    account_user = saver(routine)
    return 'not_allowed' unless account_user&.administrator?

    answer = Crm::AiTeam::Central.new(account_user).ask(thread_of(routine), routine.request, agent_kind: 'coordinator')
    answer.error_code.to_s.first(60).presence unless answer.status == 'ok'
  end

  def thread_of(routine)
    CrmAiTeamThread.find_by(id: routine.thread_id, account_id: routine.account_id, user_id: routine.user_id) ||
      CrmAiTeamThread.create!(account: routine.account, user: routine.user).tap do |thread|
        routine.update_columns(thread_id: thread.id) # rubocop:disable Rails/SkipsModelValidations
      end
  end
end
