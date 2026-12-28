class MessageTemplates::HookExecutionService
  pattr_initialize [:message!]

  def perform
    return if conversation.last_incoming_message.blank?
    return if message.auto_reply_email?
    # A call is not a chat message; greetings, out-of-office and bot replies would reach the caller as SMS.
    return if message.voice_call?
    return if ContactBlacklist.blocked?(contact)
    # Greeting, away and email collect messages are for customers, never for a WhatsApp group.
    return if conversation.group_chat?
    # Spam or another robot, says the AI: an automatic message would only feed it.
    return if CrmAiHandoff.suspected?(conversation)

    trigger_templates
  end

  private

  delegate :inbox, :conversation, to: :message
  delegate :contact, to: :conversation

  def trigger_templates
    if should_send_out_of_office_message?
      ::MessageTemplates::Template::OutOfOffice.new(conversation: conversation, content: human_away.message).perform
    end
    ::MessageTemplates::Template::Greeting.new(conversation: conversation).perform if should_send_greeting?
    ::MessageTemplates::Template::EmailCollect.new(conversation: conversation).perform if inbox.enable_email_collect && should_send_email_collect?
  end

  def should_send_out_of_office_message?
    return false if conversation.campaign.present?
    # should not send if its a tweet message
    return false if conversation.tweet?
    # should not send for outbound messages
    return false unless message.incoming?
    # prevents sending out-of-office message if an agent has sent a message in last 5 minutes
    # ensures better UX by not interrupting active conversations at the end of business hours
    return false if conversation.messages.outgoing.where(private: false).exists?(['created_at > ?', 5.minutes.ago])

    away_message_due?
  end

  def away_message_due?
    return false if human_away.nil? || human_away.message.blank?
    # An AI agent answers it: the AI tells the customer, when it matters, that nobody of the team is there (aba Saudação e horários).
    return false if inbox.ai_informs_away? && Crm::AiAgents::HumanAway.ai_answers?(message)

    conversation.messages.today.template.without_missed_call_messages.empty?
  end

  # Away now, an away period or outside the business hours (InboxAutoReplies).
  def human_away
    return @human_away if defined?(@human_away)

    @human_away = inbox.human_away
  end

  def first_message_from_contact?
    conversation.messages.outgoing.count.zero? && conversation.messages.template.without_missed_call_messages.count.zero?
  end

  # Like WhatsApp Business: the greeting goes again when the customer writes after
  # some days without messages in the conversation (greeting_resend_days).
  def back_after_silence?
    days = inbox.greeting_resend_days
    return false if days.blank?

    previous = conversation.messages.where.not(id: message.id).where(private: false)
                           .where(message_type: %i[incoming outgoing template]).maximum(:created_at)
    previous.present? && previous < days.days.ago
  end

  def should_send_greeting?
    return false if conversation.campaign.present?
    # should not send if its a tweet message
    return false if conversation.tweet?
    # should not send for outbound messages
    return false unless message.incoming?

    return false unless inbox.greeting_enabled? && inbox.greeting_message.present?

    first_message_from_contact? || back_after_silence?
  end

  def email_collect_was_sent?
    conversation.messages.where(content_type: 'input_email').present?
  end

  # TODO: we should be able to reduce this logic once we have a toggle for email collect messages
  def should_send_email_collect?
    return false if conversation.campaign.present?
    # Only react to a contact's incoming message, not to the template messages this hook creates.
    return false unless message.incoming?

    !contact_has_email? && inbox.web_widget? && !email_collect_was_sent?
  end

  def contact_has_email?
    contact.email
  end
end
