class AgentNotifications::ConversationNotificationsMailer < ApplicationMailer
  def conversation_creation(conversation, agent, _user)
    return unless smtp_config_set_or_development?

    @agent = agent
    @conversation = conversation
    inbox_name = @conversation.inbox&.sanitized_name
    subject = "#{@agent.available_name}, A new conversation [ID - #{@conversation.display_id}] has been created in #{inbox_name}."
    @action_url = app_account_conversation_url(account_id: @conversation.account_id, id: @conversation.display_id)
    send_mail_with_liquid(to: @agent.email, subject: subject) and return
  end

  def conversation_assignment(conversation, agent, _user)
    return unless smtp_config_set_or_development?

    @agent = agent
    @conversation = conversation
    subject = "#{@agent.available_name}, A new conversation [ID - #{@conversation.display_id}] has been assigned to you."
    @action_url = app_account_conversation_url(account_id: @conversation.account_id, id: @conversation.display_id)
    send_mail_with_liquid(to: @agent.email, subject: subject) and return
  end

  def conversation_mention(conversation, agent, message)
    return unless smtp_config_set_or_development?

    @agent = agent
    @conversation = conversation
    @message = message
    subject = "#{@agent.available_name}, You have been mentioned in conversation [ID - #{@conversation.display_id}]"
    @action_url = app_account_conversation_url(account_id: @conversation.account_id, id: @conversation.display_id)
    send_mail_with_liquid(to: @agent.email, subject: subject) and return
  end

  def assigned_conversation_new_message(conversation, agent, message)
    return unless smtp_config_set_or_development?
    # Don't spam with email notifications if agent is online
    return if ::OnlineStatusTracker.get_presence(message.account_id, 'User', agent.id)

    @agent = agent
    @conversation = conversation
    subject = "#{@agent.available_name}, New message in your assigned conversation [ID - #{@conversation.display_id}]."
    @action_url = app_account_conversation_url(account_id: @conversation.account_id, id: @conversation.display_id)
    send_mail_with_liquid(to: @agent.email, subject: subject) and return
  end

  def participating_conversation_new_message(conversation, agent, message)
    return unless smtp_config_set_or_development?
    # Don't spam with email notifications if agent is online
    return if ::OnlineStatusTracker.get_presence(message.account_id, 'User', agent.id)

    @agent = agent
    @conversation = conversation
    subject = "#{@agent.available_name}, New message in your participating conversation [ID - #{@conversation.display_id}]."
    @action_url = app_account_conversation_url(account_id: @conversation.account_id, id: @conversation.display_id)
    send_mail_with_liquid(to: @agent.email, subject: subject) and return
  end

  def conversation_reminder(conversation, agent, reminder)
    return unless smtp_config_set_or_development?

    @agent = agent
    @conversation = conversation
    @reminder = reminder
    subject = I18n.t('mailers.conversation_reminder.subject', agent: @agent.available_name, display_id: @conversation.display_id)
    @action_url = app_account_conversation_url(account_id: @conversation.account_id, id: @conversation.display_id)
    send_mail_with_liquid(to: @agent.email, subject: subject) and return
  end

  # A case the AI opened for the team (Crm::SupportCases::NotifyTeamJob).
  def support_case_opened(conversation, agent, support_case)
    support_case_mail(conversation, agent, support_case, 'support_case_opened')
  end

  # A case that waits for the team without news (Crm::SupportCases::RemindStaleJob).
  def support_case_stale(conversation, agent, support_case)
    support_case_mail(conversation, agent, support_case, 'support_case_stale')
  end

  # A received call nobody answered (TwilioVoice::MissedCallNoticeJob).
  def voice_call_missed(conversation, agent, call)
    return unless smtp_config_set_or_development? && call.is_a?(TwilioVoiceCall)

    @agent = agent
    @conversation = conversation
    @call = call
    subject = I18n.t('mailers.voice_call_missed.subject', display_id: call.display_id, inbox_name: conversation.inbox&.sanitized_name)
    @action_url = call.call_log_url
    send_mail_with_liquid(to: @agent.email, subject: subject) and return
  end

  # Somebody took over the agent's conversation, or invited them to answer one together (ConversationAttendanceNotice).
  def conversation_taken_over(conversation, agent, taker)
    attendance_mail(conversation, agent, taker, :conversation_taken_over)
  end

  def conversation_invite(conversation, agent, inviter)
    attendance_mail(conversation, agent, inviter, :conversation_invite)
  end

  private

  def attendance_mail(conversation, agent, colleague, kind)
    return unless smtp_config_set_or_development? && colleague.is_a?(User)

    @agent = agent
    @conversation = conversation
    @colleague = colleague
    @attendance_kind = kind
    subject = I18n.t("mailers.#{kind}.subject", user_name: colleague.available_name, display_id: conversation.display_id)
    @action_url = app_account_conversation_url(account_id: @conversation.account_id, id: @conversation.display_id)
    send_mail_with_liquid(to: @agent.email, subject: subject) and return
  end

  def support_case_mail(conversation, agent, support_case, kind)
    return unless smtp_config_set_or_development? && support_case.is_a?(SupportCase)

    @agent = agent
    @conversation = conversation
    @support_case = support_case
    @case_kind = kind
    subject = I18n.t("mailers.#{kind}.subject", display_id: @conversation.display_id, title: support_case.title.truncate(80))
    @action_url = "#{app_account_url(@conversation.account_id)}/crm/attendance/cases/#{support_case.id}"
    send_mail_with_liquid(to: @agent.email, subject: subject) and return
  end

  def support_case_locals
    kind = @case_kind
    {
      case_greeting: I18n.t('mailers.support_case.greeting', agent: @agent.available_name),
      case_intro: I18n.t("mailers.#{kind}.intro", display_id: @conversation.display_id, inbox_name: @conversation.inbox&.sanitized_name),
      case_title_label: I18n.t('mailers.support_case.title_label'),
      case_title: @support_case.title.to_s,
      case_details_label: I18n.t('mailers.support_case.details_label'),
      case_details: @support_case.details.to_s.truncate(1000),
      case_action: I18n.t('mailers.support_case.action')
    }
  end

  def missed_call_locals
    {
      call_greeting: I18n.t('mailers.voice_call_missed.greeting', agent: @agent.available_name),
      call_intro: I18n.t('mailers.voice_call_missed.intro', display_id: @call.display_id, inbox_name: @conversation.inbox&.sanitized_name),
      call_text: @call.missed_notice_text,
      call_action: I18n.t('mailers.voice_call_missed.action')
    }
  end

  def attendance_locals
    texts = "mailers.#{@attendance_kind}"
    {
      attendance_greeting: I18n.t("#{texts}.greeting", agent: @agent.available_name),
      attendance_intro: I18n.t("#{texts}.intro", display_id: @conversation.display_id, inbox_name: @conversation.inbox&.sanitized_name,
                                                 user_name: @colleague.available_name),
      attendance_action: I18n.t("#{texts}.action")
    }
  end

  def liquid_locals
    locals = super.merge({ notification_settings_url: "#{app_account_url(@conversation.account_id)}/profile/settings" })
    return locals.merge(support_case_locals) if @support_case
    return locals.merge(missed_call_locals) if @call
    return locals.merge(attendance_locals) if @colleague
    return locals unless @reminder

    locals.merge(
      reminder_greeting: I18n.t('mailers.conversation_reminder.greeting', agent: @agent.available_name),
      reminder_intro: I18n.t('mailers.conversation_reminder.intro', display_id: @conversation.display_id,
                                                                    inbox_name: @conversation.inbox&.sanitized_name),
      reminder_note_label: I18n.t('mailers.conversation_reminder.note_label'),
      reminder_note: @reminder.note.to_s,
      reminder_has_note: @reminder.note.present?,
      reminder_no_note: I18n.t('mailers.conversation_reminder.no_note'),
      reminder_action: I18n.t('mailers.conversation_reminder.action')
    )
  end

  def liquid_droppables
    super.merge({
                  user: @agent,
                  conversation: @conversation,
                  inbox: @conversation.inbox,
                  message: @message
                })
  end
end
