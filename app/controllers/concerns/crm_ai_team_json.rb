# JSON of the Equipe de IA screens (Central de IA, settings, activity log).
module CrmAiTeamJson
  private

  def ai_team_thread_json(thread, messages: nil)
    json = { id: thread.id, title: thread.title, last_message_at: thread.last_message_at&.to_i, created_at: thread.created_at.to_i }
    json[:messages] = messages.map { |message| ai_team_message_json(message) } if messages
    json
  end

  def ai_team_message_json(message)
    { id: message.id, role: message.role, agent_kind: message.agent_kind, content: message.content, actions: message.actions || [],
      status: message.status, error_code: message.error_code, created_at: message.created_at.to_i }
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
      allowed: Crm::AiTeam::Catalog.allowed?(account_user, kind) }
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
    leads = activity.payload['leads']
    return unless activity.kind.in?(%w[proposal action]) && leads.is_a?(Array)

    { query: activity.payload['query'], count: leads.size, leads: leads, approve_label: activity.payload['approve_label'] }.compact
  end

  # notice: what was done, in words (the Qualificador, the Criador de agentes), for the alert and the log.
  # agent_id / link: the AI agent the Criador de agentes created or changed, and the button that opens it.
  def ai_team_result_json(activity)
    result = activity.result.to_h
    { created: result['created'], qualified: result['qualified'], queued: result['queued'], skipped: result['skipped'],
      notice: result['notice'], agent_id: result['agent_id'], link: result['link'] }.compact.presence
  end
end
