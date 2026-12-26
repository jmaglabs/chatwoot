# Wires the chatbots to what happens in a conversation: customer messages go to
# the chatbot in charge, and it stops as soon as a person takes over.
class CrmChatbotListener < BaseListener
  def message_created(event)
    message = extract_message_and_account(event)[0]
    return if message.private? || message.inbox.nil?

    if message.incoming?
      schedule(message)
    elsif person_reply?(message)
      stop(message.conversation, 'human_took_over')
    end
  rescue StandardError => e
    report(e)
  end

  # On the website chat the option picked is saved in the message of the menu.
  def message_updated(event)
    message = extract_message_and_account(event)[0]
    picked(message) if message.outgoing? && message.input_select? && message.submitted_values.present?
  rescue StandardError => e
    report(e)
  end

  def conversation_status_changed(event)
    conversation = extract_conversation_and_account(event)[0]
    stop(conversation, conversation.resolved? ? 'conversation_resolved' : 'human_took_over') unless conversation.pending?
    give_back(conversation) if conversation.resolved?
  rescue StandardError => e
    report(e)
  end

  def assignee_changed(event)
    conversation = extract_conversation_and_account(event)[0]
    stop(conversation, 'human_took_over') if conversation.assignee_id.present?
  rescue StandardError => e
    report(e)
  end

  private

  # Runs inside the message/conversation commit: never break the caller.
  def report(error)
    ChatwootExceptionTracker.new(error).capture_exception
  end

  def person_reply?(message)
    return false unless message.outgoing?
    return true if message.sender_type == 'User'

    # Sent from the phone: the conversation stays pending, waiting for a person to take it.
    message.content_attributes['external_echo'].present? && Conversations::PendingRule.waiting_to_be_taken?(message.conversation)
  end

  def schedule(message)
    return if message.voice_call? || message.auto_reply_email?
    return unless Crm::Chatbots.run_for(message.conversation) || Crm::Chatbots.in_charge?(message.conversation)

    Crm::Chatbots::MessageJob.set(wait: Crm::Chatbots::MessageJob::DEBOUNCE).perform_later(message.id)
  end

  def picked(message)
    title = message.submitted_values.first['title']
    outbound_id = message.content_attributes['crm_outbound_id']
    run = Crm::Chatbots.run_for(message.conversation) if outbound_id && title.present?
    Crm::Chatbots::ChoiceJob.perform_later(run.id, outbound_id, title) if run
  end

  def stop(conversation, reason)
    run = Crm::Chatbots.run_for(conversation)
    Crm::Chatbots::Runner.new(run).cancel!(reason) if run
  end

  # The next contact starts with the chatbot again.
  def give_back(conversation)
    CrmChatbotRun.where(conversation_id: conversation.id, ai_in_charge: true).find_each { |run| run.update!(ai_in_charge: false) }
  end
end
