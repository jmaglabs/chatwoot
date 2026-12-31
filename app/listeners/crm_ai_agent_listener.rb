# Wires CRM AI agents to conversation events: customer messages schedule an
# answer, a human public reply takes the conversation over (pausing the AI, or
# attending the open alert of a handoff), and resolving a conversation gives it
# back to the AI for the next contact (starting from the beginning again; see
# Crm::AiAgents::BackOnResolve for when it does not).
# What a macro that waits for silence sends does not take over from the AI: when
# the customer answers, the macro stops and the AI goes on.
class CrmAiAgentListener < BaseListener
  def message_created(event)
    message = extract_message_and_account(event)[0]
    return if message.private? || message.inbox.nil?

    message.incoming? ? schedule_answer(message) : team_answered(message)
  rescue StandardError => e
    report(e)
  end

  # The channel refused, after the fact, a message the AI sent for a case.
  def message_updated(event)
    message = extract_message_and_account(event)[0]
    Crm::SupportCases.message_failed(message) if message.outgoing? && message.failed?
  rescue StandardError => e
    report(e)
  end

  def conversation_resolved(event)
    conversation = extract_conversation_and_account(event)[0]
    Crm::AiAgents::BackOnResolve.resolved(conversation)
    CrmAiConversationAgent.where(conversation_id: conversation.id).delete_all
  rescue StandardError => e
    report(e)
  end

  private

  # Runs inside the message/conversation commit: never break the caller.
  def report(error)
    ChatwootExceptionTracker.new(error).capture_exception
  end

  def schedule_answer(message)
    return unless AccountModules.enabled?(message.account, 'ai_agents')
    return if message.content.blank? && !media_read?(message.account)
    return unless Crm::AiAgents.active_for_inbox?(message.inbox)
    return if Crm::AiAgents.contact_ai_blocked?(message.conversation)
    # The chatbot answers first and calls the AI when it is its turn.
    return if Crm::Chatbots.in_charge?(message.conversation)

    Crm::AiAgents::MessageJob.set(wait: Crm::AiAgents::MessageJob::DEBOUNCE).perform_later(message.id)
  end

  def team_answered(message)
    return unless message.outgoing?

    if message.sender_type == 'User'
      human_takeover(message)
    elsif phone_reply?(message)
      wait_for_person(message.conversation)
    end
  end

  # Some channels save the attachments after the message: what came in it is seen later, by the job.
  def media_read?(account)
    agents = CrmAiAgent.where(account_id: account.id, enabled: true)
    %i[hear_audio see_images read_pdfs see_videos].map { |option| agents.where(option => true) }.reduce(:or).exists?
  end

  def human_takeover(message)
    # Even when the agent left the inbox later, the alert was attended.
    CrmAiHandoff.alerts.where(conversation_id: message.conversation_id).find_each { |handoff| handoff.acknowledge!(message.sender) }
    CrmAiHandoff.claim!(message.conversation, message.sender) unless MacroRun.sent?(message)
    agent = CrmAiAgent.for_conversation(message.conversation)
    return if agent.nil? || (MacroRun.sent?(message) && ai_in_charge?(message.conversation))

    Crm::AiAgents.cancel_queued(message.conversation)
    return if CrmAiHandoff.paused_for?(message.conversation)

    CrmAiHandoff.create!(account_id: message.account_id, conversation_id: message.conversation_id, crm_ai_agent: agent,
                         reason: 'manual', status: 'acknowledged', acknowledged_by: message.sender, acknowledged_at: Time.current)
  end

  # Sent by the team from the phone (WhatsApp, Instagram…), without saying who sent it.
  def phone_reply?(message)
    message.content_attributes['external_echo'].present? && Conversations::PendingRule.waiting_to_be_taken?(message.conversation)
  end

  # "Conversa nova nasce pendente": it stays pending until someone takes it, and
  # neither the AI nor a bot answers over who wrote from the phone.
  def wait_for_person(conversation)
    return unless conversation.inbox.active_bot?

    Crm::AiAgents.cancel_queued(conversation)
    return if CrmAiHandoff.paused_for?(conversation)

    CrmAiHandoff.create!(account_id: conversation.account_id, conversation_id: conversation.id, reason: 'manual',
                         crm_ai_agent: CrmAiAgent.for_conversation(conversation), status: 'acknowledged', acknowledged_at: Time.current)
  end

  def ai_in_charge?(conversation)
    conversation.assignee_id.nil? && !CrmAiHandoff.paused_for?(conversation)
  end
end
