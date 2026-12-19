module InboxBotStatus
  extend ActiveSupport::Concern

  # A bot whose account module is off (agent_bots, ai_agents) does not answer,
  # so new conversations start open for the team.
  def active_bot?
    (agent_bot_active? && AccountModules.enabled?(account, 'agent_bots')) || dialogflow_active? ||
      (crm_ai_agent_active? && AccountModules.enabled?(account, 'ai_agents'))
  end

  # An internal AI agent answers here, so new conversations start pending.
  def crm_ai_agent_active?
    CrmAiAgent.active_for(self).present?
  end

  # Automation mode of the inbox. An inbox uses either internal AI agents or
  # an external bot (Agent Bot or Dialogflow), never both: 'crm_ai_agents',
  # 'external_bot' or nil when nothing answers automatically.
  def automation_mode
    return 'external_bot' if external_bot_active?
    return 'crm_ai_agents' if crm_ai_agents_linked?

    nil
  end

  def external_bot_active?
    agent_bot_active? || dialogflow_active?
  end

  def conflicting_bot_provider(provider)
    return 'Agent Bot' if provider != :agent_bot && agent_bot_active?
    return 'Dialogflow' if provider != :dialogflow && dialogflow_active?
    return I18n.t('errors.inboxes.crm_ai_agents_provider') if provider != :crm_ai_agents && crm_ai_agents_linked?

    nil
  end

  def crm_ai_agents_linked?
    CrmAiAgentInbox.exists?(inbox_id: id) || CrmAiRouterInbox.exists?(inbox_id: id)
  end

  # A linked agent or router may be turned off: the inbox keeps its mode, but nobody
  # answers on its own.
  def answers_automatically?
    external_bot_active? || crm_ai_agent_active?
  end

  # An agent or bot left this inbox, or was turned off: when nothing else
  # answers here, the conversations that waited for it go to the team.
  def release_bot_conversations_later
    Inboxes::ReleaseBotConversationsJob.schedule(id) unless answers_automatically?
  end

  private

  # Bot links can outlive their bot until async cleanup runs.
  def agent_bot_active?
    AgentBotInbox.active.joins(:agent_bot).exists?(inbox_id: id)
  end

  def dialogflow_active?
    hooks.exists?(account_id: account_id, app_id: %w[dialogflow], status: 'enabled')
  end
end
