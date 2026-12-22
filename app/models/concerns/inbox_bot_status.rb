module InboxBotStatus
  extend ActiveSupport::Concern

  INTERNAL_PROVIDERS = %i[crm_ai_agents chatbot].freeze

  # A bot whose account module is off (agent_bots, ai_agents, chatbots) does not answer,
  # so new conversations start open for the team.
  def active_bot?
    non_ai_bot_active? || (crm_ai_agent_active? && AccountModules.enabled?(account, 'ai_agents'))
  end

  # Whether a bot answers this contact here: nothing answers who is in the
  # blacklist, and the AI agents do not answer a contact with the AI blocked
  # (CrmContactAiBlock); a chatbot or an external bot still does.
  def bot_answers?(contact)
    return false if ContactBlacklist.blocked?(contact)
    return active_bot? unless CrmContactAiBlock.blocked?(contact)

    non_ai_bot_active?
  end

  # A published chatbot answers here (and the account has the module).
  def chatbot_active?
    AccountModules.enabled?(account, 'chatbots') && CrmChatbot.live_in(self).exists?
  end

  # An internal AI agent answers here, so new conversations start pending.
  def crm_ai_agent_active?
    CrmAiAgent.active_for(self).present?
  end

  # Automation mode of the inbox: 'external_bot' (Agent Bot or Dialogflow),
  # 'crm_ai_agents', 'chatbot', 'chatbot_and_ai' or nil when nothing answers
  # automatically. An external bot never shares the inbox with the others.
  def automation_mode
    return 'external_bot' if external_bot_active?
    return crm_ai_agents_linked? ? 'chatbot_and_ai' : 'chatbot' if chatbots_linked?

    'crm_ai_agents' if crm_ai_agents_linked?
  end

  def external_bot_active?
    agent_bot_active? || dialogflow_active?
  end

  # Chatbots and internal AI agents can share an inbox; external bots cannot.
  def conflicting_bot_provider(provider)
    return 'Agent Bot' if provider != :agent_bot && agent_bot_active?
    return 'Dialogflow' if provider != :dialogflow && dialogflow_active?

    internal_provider_name unless INTERNAL_PROVIDERS.include?(provider)
  end

  def chatbots_linked?
    CrmChatbotInbox.exists?(inbox_id: id)
  end

  def crm_ai_agents_linked?
    CrmAiAgentInbox.exists?(inbox_id: id) || CrmAiRouterInbox.exists?(inbox_id: id)
  end

  # A linked agent or router may be turned off: the inbox keeps its mode, but nobody
  # answers on its own.
  def answers_automatically?
    external_bot_active? || crm_ai_agent_active? || chatbot_active?
  end

  # An agent or bot left this inbox, or was turned off: when nothing else
  # answers here, the conversations that waited for it go to the team.
  def release_bot_conversations_later
    Inboxes::ReleaseBotConversationsJob.schedule(id) unless answers_automatically?
  end

  private

  # Agent Bot, Dialogflow or a published chatbot: they follow fixed rules, not the AI.
  def non_ai_bot_active?
    (agent_bot_active? && AccountModules.enabled?(account, 'agent_bots')) || dialogflow_active? || chatbot_active?
  end

  def internal_provider_name
    return I18n.t('errors.inboxes.crm_ai_agents_provider') if crm_ai_agents_linked?

    I18n.t('errors.inboxes.chatbot_provider') if chatbots_linked?
  end

  # Bot links can outlive their bot until async cleanup runs.
  def agent_bot_active?
    AgentBotInbox.active.joins(:agent_bot).exists?(inbox_id: id)
  end

  def dialogflow_active?
    hooks.exists?(account_id: account_id, app_id: %w[dialogflow], status: 'enabled')
  end
end
