# Atendimento: messages of the team, answers of the AI, what changed in the conversations, cases, reminders,
# macros and chatbots.
class ActivityLog::Sources::Service < ActivityLog::Sources::Base
  # Steps of a case that are of the customer, not of the team or of the AI.
  CUSTOMER_STEPS = [SupportCaseEvent::CUSTOMER_ANSWERED, SupportCaseEvent::CUSTOMER_ADDED].freeze
  PHONE_ECHO = "(messages.content_attributes #>> '{}')::jsonb ->> 'external_echo' = 'true'".freeze

  def all
    [messages, phone_messages, conversation_events, ai_answers, handoffs, returns, cases, case_steps, reminders, macros, chatbots]
  end

  private

  def outgoing
    scoped(Message).where(message_type: :outgoing)
  end

  def messages
    source('message', outgoing.where(sender_type: 'User'), user: :sender_id, includes: [:sender, WHERE]) do |message|
      row(message.private? ? 'note_added' : 'message_sent', person(message.sender), conversation_data(message.conversation))
    end
  end

  # Sent on the phone of the number, outside of the platform: a person, but it is not known who.
  def phone_messages
    everyone = ->(scope, id) { id ? scope.none : scope }
    source('phone_message', outgoing.where(sender_id: nil).where(PHONE_ECHO), nobody: nil, who: { people: everyone }, includes: [WHERE]) do |message|
      row('message_sent_on_phone', ActivityLog::Actor.new(type: 'person'), conversation_data(message.conversation))
    end
  end

  def conversation_events
    texts = ActivityLog::EventTexts.new(account)
    scope = without_call_lines(scoped(Message).where(message_type: :activity))
    source('event', scope, nobody: nil, who: texts.filters, includes: [WHERE]) do |message|
      row('conversation_event', texts.actor(message.content), text: message.content, **conversation_data(message.conversation))
    end
  end

  # The line a call leaves in the conversation: the call is already in the list.
  def without_call_lines(scope)
    CallLogPresenter::MODELS.values.reduce(scope) do |messages, model|
      messages.where.not(id: scoped(model).where.not(message_id: nil).select(:message_id))
    end
  end

  def ai_answers
    scope = scoped(CrmAiRun).where(outcome: %w[replied not_sent])
    source('ai_run', scope, agent: :crm_ai_agent_id, nobody: :ai, includes: [:crm_ai_agent, WHERE]) do |run|
      actor = ActivityLog::Actor.new(type: 'ai', id: run.crm_ai_agent_id, name: run.agent_name)
      row(run.outcome == 'replied' ? 'ai_replied' : 'ai_not_sent', actor, problem: run.problem, **conversation_data(run.conversation))
    end
  end

  def handoffs
    source('handoff', scoped(CrmAiHandoff), agent: :crm_ai_agent_id, nobody: :ai, includes: [:crm_ai_agent, WHERE]) do |handoff|
      row('ai_handoff', ai(handoff.crm_ai_agent), reason: handoff.reason, **conversation_data(handoff.conversation))
    end
  end

  def returns
    scope = scoped(CrmAiHandoff).where.not(released_at: nil)
    source('handoff_released', scope, at: :released_at, user: :released_by_id, includes: [:released_by, WHERE]) do |handoff|
      row('ai_released', person_or_automation(handoff.released_by), conversation_data(handoff.conversation))
    end
  end

  def cases
    authors = {
      ai: ->(scope, id) { scope.where(opened_by_id: nil).where(id ? { crm_ai_agent_id: id } : 'support_cases.crm_ai_agent_id IS NOT NULL') },
      automation: ->(scope, _id) { scope.where(opened_by_id: nil, crm_ai_agent_id: nil) }
    }
    scope = SupportCase.where(conversation_id: conversation_ids)
    source('case', scope, user: :opened_by_id, who: authors, includes: [:opened_by, :crm_ai_agent, WHERE]) do |support_case|
      actor = person(support_case.opened_by) || (support_case.crm_ai_agent ? ai(support_case.crm_ai_agent) : ActivityLog::Actor.automation)
      row('case_opened', actor, title: support_case.title, **conversation_data(support_case.conversation))
    end
  end

  def case_steps
    scope = SupportCaseEvent.where.not(kind: CUSTOMER_STEPS).where(support_case_id: SupportCase.where(conversation_id: conversation_ids).select(:id))
    source('case_step', scope, user: :user_id, includes: [:user, { support_case: WHERE }]) do |step|
      row("case_#{step.kind}", person_or_automation(step.user), title: step.support_case.title, **conversation_data(step.support_case.conversation))
    end
  end

  def conversation_ids
    Conversation.unscoped.where(account_id: account.id).select(:id)
  end

  # The ones the AI creates are in Trabalho da IA.
  def reminders
    scope = scoped(ConversationReminder).where.not(created_by_id: nil)
    source('reminder', scope, user: :created_by_id, nobody: nil, includes: [:created_by, WHERE]) do |reminder|
      row('reminder_created', person(reminder.created_by), remind_at: reminder.remind_at, **conversation_data(reminder.conversation))
    end
  end

  def macros
    source('macro', scoped(MacroRun), user: :user_id, includes: [:user, WHERE]) do |run|
      row('macro_run', person_or_automation(run.user), name: run.macro_name, **conversation_data(run.conversation))
    end
  end

  def chatbots
    source('chatbot', scoped(CrmChatbotRun), includes: [:chatbot, WHERE]) do |run|
      row('chatbot_run', ActivityLog::Actor.automation, name: run.chatbot&.name, status: run.status, **conversation_data(run.conversation))
    end
  end
end
