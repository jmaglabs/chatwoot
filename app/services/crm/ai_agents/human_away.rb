# When nobody of the team answers the inbox now (InboxAutoReplies#human_away:
# away now, an away period or outside the business hours), the AI agent knows
# it: its prompt says so (.prompt_section) and, when it passes the conversation
# to a person, the customer is told that the team is away and when it returns
# (.customer_text) instead of the handoff message. The handoff still happens, so
# the team finds the conversation when it is back.
#
# Only with "a IA avisa" on (InboxAutoReplies#ai_informs_away?, every inbox but voice). The automatic away
# message of the inbox is not sent while an AI agent answers the conversation
# (.ai_answers?), so the customer does not get both.
module Crm::AiAgents::HumanAway
  # Why nobody of the team answers this conversation now, or nil. Only when the
  # inbox lets the AI tell it ("a IA avisa", every inbox but voice).
  def self.for(conversation)
    inbox = conversation&.inbox
    inbox.human_away if inbox&.ai_informs_away?
  end

  # The prompt section of this conversation, or nil.
  def self.prompt_for(conversation)
    away = self.for(conversation)
    away && prompt_section(away, conversation.inbox)
  end

  # True when an AI agent will answer this customer message.
  def self.ai_answers?(message)
    conversation = message.conversation
    return false unless AccountModules.enabled?(conversation.account, 'ai_agents')

    agent = Crm::AiAgents::TurnGuard.new(message, conversation).agent
    agent.present? && agent.hours.open? && Crm::AiAgents::EntryFilter.new(agent, conversation, message).pass?
  end

  # When the team returns, in the zone of the inbox ("22/12 às 08:00"), or nil.
  def self.until_text(away, inbox)
    return if away&.until_time.nil?

    local = away.until_time.in_time_zone(inbox.auto_reply_time_zone)
    Crm::AiAgents.in_account_language(inbox.account) do
      I18n.t('crm_ai_agents.away.until', date: local.strftime('%d/%m'), time: local.strftime('%H:%M'))
    end
  end

  # What the customer is told when the AI passes the conversation while the team is away.
  def self.customer_text(away, inbox)
    return away.message.strip if away.message.present?

    returns = until_text(away, inbox)
    Crm::AiAgents.in_account_language(inbox.account) do
      returns ? I18n.t('crm_ai_agents.away.handoff_until', until: returns) : I18n.t('crm_ai_agents.away.handoff')
    end
  end

  def self.prompt_section(away, inbox)
    return if away.nil?

    returns = until_text(away, inbox)
    lines = ["## Nobody of the team is available now\nNo person of the team answers this conversation now" \
             "#{" (they are back on #{returns})" if returns}. Keep helping the customer with what you can. Do not " \
             'say that a person will answer soon. When the customer asks for a person or needs one, call the handoff tool as ' \
             'usual: the customer is told automatically that the team is away and when it is back, and the team sees the ' \
             'conversation when it returns.']
    if away.message.present?
      lines << 'When the customer asks if someone is available or when the team is back, say it in your own words. The ' \
               "notice of the company for this time is: \"#{away.message.strip}\""
    end
    lines.join("\n")
  end
end
