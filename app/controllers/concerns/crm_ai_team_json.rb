# JSON of the Equipe de IA screens (Central de IA, settings, activity log).
module CrmAiTeamJson
  private

  def ai_team_thread_json(thread, messages: nil)
    json = { id: thread.id, title: thread.title, last_message_at: thread.last_message_at&.to_i, created_at: thread.created_at.to_i }
    if messages
      runs = ai_team_learning_runs(messages)
      json[:messages] = messages.map { |message| ai_team_message_json(message, runs) }
    end
    json
  end

  def ai_team_message_json(message, runs = {})
    { id: message.id, role: message.role, agent_kind: message.agent_kind, content: message.content,
      actions: ai_team_actions_json(message.actions || [], runs), status: message.status, error_code: message.error_code,
      created_at: message.created_at.to_i }
  end

  # A reading of the Curador de conhecimento shows how far it got (read of requested) while it runs.
  def ai_team_actions_json(actions, runs)
    actions.map do |action|
      run = action.is_a?(Hash) && action['type'] == 'learning_run' ? runs[action['run_id']] : nil
      next action if run.nil?

      action.merge('state' => run.display_status == 'running' ? action['state'] : 'done',
                   'read' => run.items_processed, 'requested' => run.details.to_h['requested'].to_i)
    end
  end

  def ai_team_learning_runs(messages)
    ids = messages.flat_map { |message| Array(message.actions) }
                  .filter_map { |action| action['run_id'] if action.is_a?(Hash) && action['type'] == 'learning_run' }
    return {} if ids.empty?

    CrmAiBackgroundRun.where(id: ids.uniq, account_id: messages.first.account_id).index_by(&:id)
  end

  def ai_team_agent_json(agent, account_user)
    kind = agent.kind
    info = Crm::AiTeam::Catalog.info(kind)
    { kind: kind, enabled: agent.switched_on?, autonomy: agent.autonomy, autonomies: Crm::AiTeam::Catalog.autonomies(kind),
      daily_limit: agent.daily_limit,
      monthly_limit: agent.monthly_limit, business_hours_only: agent.business_hours_only,
      available: Crm::AiTeam::Catalog.available?(kind), acts: info[:acts], suggests: info[:suggests] == true,
      chat: Crm::AiTeam::Catalog.chat?(kind), instructions: Crm::AiTeam::Catalog.instructions?(kind),
      custom_instructions: agent.custom_instructions.to_s, max_instructions: CrmAiTeamAgent::MAX_INSTRUCTIONS,
      permission: Crm::AiTeam::Catalog.permission_label(kind), rules: Crm::AiTeam::Catalog.rules(kind),
      merged_into: Crm::AiTeam::Catalog.merged_into(kind), own_switch: Crm::AiTeam::Catalog.own_switch?(kind),
      allowed: Crm::AiTeam::Catalog.allowed?(account_user, kind) }.merge(ai_team_learning_json(agent, account_user))
  end

  # The Curador de conhecimento: how often it reads, how much, from what amount a request
  # asks for a confirmation, what waits for the review of this person (the same ones the Cérebro
  # lists to them, see CrmKnowledgeSuggestion.within_reach_of) and its last reading.
  def ai_team_learning_json(agent, account_user)
    return {} unless agent.curator?

    settings = CrmAiSetting.for(agent.account)
    { learning: { schedule: settings.learning_columns? ? settings.self_learning_schedule : 'daily',
                  schedules: CrmAiSetting::LEARNING_SCHEDULES, daily_limit: settings.learning_daily_limit,
                  max_daily_limit: CrmAiSetting::MAX_LEARNING_DAILY_LIMIT,
                  confirm_cents: settings.learning_columns? ? settings.self_learning_confirm_cents : 100,
                  pending: CrmKnowledgeSuggestion.where(account_id: agent.account_id).within_reach_of(account_user).pending.count,
                  running: Crm::Ai::SelfLearningRequest.running?(agent.account),
                  last_run: Crm::Ai::SelfLearningRequest.run_json(Crm::Ai::SelfLearningRequest.latest(agent.account)),
                  daily: Crm::Ai::DailyReadingEstimate.new(agent.account, settings).payload } }
  end

  def ai_team_schedule_json(schedule)
    { id: schedule.id, agent_kind: schedule.agent_kind, prompt: schedule.prompt, hour: schedule.hour, enabled: schedule.enabled,
      thread_id: schedule.thread_id, last_run_on: schedule.last_run_on&.iso8601 }
  end

  def ai_team_activity_json(activity, users, conversations = {})
    { id: activity.id, agent_kind: activity.agent_kind, kind: activity.kind, status: activity.status, action: activity.action,
      summary: activity.summary, thread_id: activity.thread_id, conversation_id: activity.conversation_id,
      conversation_display_id: conversations[activity.conversation_id],
      user: ai_team_person_json(users[activity.user_id]), decided_by: ai_team_person_json(users[activity.decided_by_id]),
      decided_at: activity.decided_at&.to_i, created_at: activity.created_at.to_i,
      proposal: ai_team_proposal_json(activity), result: ai_team_result_json(activity) }.merge(ai_team_instructions_json(activity))
  end

  def ai_team_person_json(user)
    user && { id: user.id, name: user.available_name }
  end

  # A change of the Instruções personalizadas: the saved version ("" = back to the default).
  def ai_team_instructions_json(activity)
    return {} unless activity.kind == 'settings'

    { instructions: activity.payload['instructions'].to_s }
  end

  # What a proposal offers (the companies the Prospector found, the leads the Qualificador scored or
  # will contact), for the buttons of the log. approve_label: the text of the approve button, when the
  # agent wrote one.
  def ai_team_proposal_json(activity)
    leads = activity.payload['leads'] || ai_team_task_lines(activity)
    return unless activity.kind.in?(%w[proposal action]) && leads.is_a?(Array)

    { query: activity.payload['query'], count: leads.size, leads: leads, approve_label: activity.payload['approve_label'] }.compact
  end

  # The tasks of a plan of the Agente geral, listed and decided in the log like the leads.
  def ai_team_task_lines(activity)
    return unless activity.agent_kind == 'coordinator'

    Array(activity.payload['tasks']).map { |task| { name: "#{task['agent_name']}: #{task['title']}", note: task['request'] } }.presence
  end

  # notice: what was done, in words (the Qualificador, the Criador de agentes), for the alert and the log.
  # agent_id / link: the AI agent the Criador de agentes created or changed, and the button that opens it.
  # run_id: the reading the Curador de conhecimento started.
  def ai_team_result_json(activity)
    result = activity.result.to_h
    { created: result['created'], qualified: result['qualified'], queued: result['queued'], skipped: result['skipped'],
      notice: result['notice'], agent_id: result['agent_id'], link: result['link'], run_id: result['run_id'] }.compact.presence
  end
end
