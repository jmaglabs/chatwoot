# The actions of an AI agent that help the team in the conversation itself
# (part of Crm::AiAgents::Actions):
# - create_reminder: a reminder (ConversationReminder) for the person who
#   receives the handoffs, cancelled when the customer writes. Without that
#   person the tool is not offered: a team alone has nobody to remind.
# - add_label: one of the labels of the account, never a new one and never
#   taken off; activity and automations follow as when a person adds it.
module Crm::AiAgents::TeamActions
  MAX_LABELS = 30
  TIME_FORMAT = /\A\s*(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2})\s*\z/

  private

  # --- create_reminder ---

  def reminder_person
    @agent.handoff_assignee if @agent.handoff_assignee_id.present?
  end

  def create_reminder(arguments)
    return line(:reminder_unavailable) if reminder_person.nil?

    remind_at = local_time(arguments['remind_at'])
    return line(:reminder_invalid, reason: with_account_locale { I18n.t('crm_ai_agents.errors.reminder_bad_time') }) if remind_at.nil?

    note = arguments['note'].to_s.squish.truncate(ConversationReminder::MAX_NOTE_LENGTH).presence
    return if ConversationReminder.pending.exists?(conversation_id: @conversation.id, user_id: reminder_person.id,
                                                   remind_at: remind_at, note: note)

    save_reminder(remind_at, note)
  end

  def save_reminder(remind_at, note)
    reminder = ConversationReminder.new(account_id: @conversation.account_id, conversation: @conversation, user: reminder_person,
                                        remind_at: remind_at, note: note, cancel_on_reply: true, armed_at: Time.current)
    saved = with_account_locale { reminder.save }
    return line(:reminder_invalid, reason: reminder.errors.full_messages.first) unless saved

    track('create_reminder')
    line(:reminder_created, user: reminder_person.name, at: with_account_locale { I18n.l(remind_at.in_time_zone(hours_zone), format: :short) })
  end

  def local_time(value)
    parts = TIME_FORMAT.match(value.to_s)&.captures&.map(&:to_i)
    parts && hours_zone.local(*parts)
  rescue ArgumentError
    nil
  end

  def hours_zone
    @hours_zone ||= Crm::AiAgents::Schedule.time_zone(@conversation.account)
  end

  def reminder_section
    return unless capability?('create_reminder') && reminder_person

    "### Reminders (create_reminder)\nA reminder goes to #{reminder_person.name}, who comes back to this conversation at that " \
      'time; it is cancelled when the customer writes again. Use the time zone of "Now". Never promise the customer an exact time.'
  end

  # --- add_label ---

  def add_label(arguments)
    title = arguments['label'].to_s.strip.downcase
    # The name the model wrote stays in the note only, not in the run.
    return line(:label_unknown, name: arguments['label'].to_s.squish.truncate(40)) unless account_labels.include?(title)
    return line(:label_present, label: title) if @conversation.label_list.include?(title)

    @conversation.add_labels([title])
    track('add_label')
    line(:label_added, label: title)
  end

  def account_labels
    @account_labels ||= Label.for_conversations.where(account_id: @conversation.account_id).order(:title).limit(MAX_LABELS).pluck(:title)
  end

  def label_section
    return unless capability?('add_label')
    return "### Labels (add_label)\nThe account has no label: do not call add_label." if account_labels.empty?

    present = @conversation.label_list
    lines = account_labels.map { |title| "- #{title}#{' [already on this conversation]' if present.include?(title)}" }
    "### Labels (add_label)\n#{lines.join("\n")}"
  end
end
