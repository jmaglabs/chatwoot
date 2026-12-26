module SupportTriage::Pilot
  def self.accepts_message?(message)
    message.incoming? && !message.private? && message.content.present? &&
      message.inbox_id.to_s == ENV['CRM_TRIAGE_PILOT_INBOX_ID'] && left_to_pilot?(message.conversation)
  end

  # An enabled CRM AI agent owns the inbox, or the team blocked the AI for
  # this contact ("Bloquear IA"): the pilot, which answers with AI, stays out.
  # So does it once the conversation waits for a person.
  def self.left_to_pilot?(conversation)
    !Crm::AiAgents.active_for_inbox?(conversation.inbox) && !Crm::AiAgents.contact_ai_blocked?(conversation) &&
      !Conversations::PendingRule.passed_to_team?(conversation)
  end

  def self.bot_for(conversation)
    return unless conversation.inbox_id.to_s == ENV['CRM_TRIAGE_PILOT_INBOX_ID']
    return unless conversation.pending? && conversation.assignee_id.nil?
    return unless left_to_pilot?(conversation)

    bot = active_bot(conversation.inbox)
    return unless bot&.account_id == conversation.account_id

    bot
  end

  def self.deliver(conversation, bot, content, source_id)
    Messages::MessageBuilder.new(bot, conversation, { content: content, source_id: source_id, message_type: :outgoing }).perform
  end

  def self.active_bot(inbox)
    return unless inbox.api? && inbox.agent_bot_inbox&.active?

    bot = inbox.agent_bot
    return unless bot

    bot if bot.id.to_s == ENV['CRM_TRIAGE_PILOT_BOT_ID'] && bot.outgoing_url.blank?
  end
  private_class_method :active_bot
end
