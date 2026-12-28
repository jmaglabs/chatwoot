# The way back of a case. The AI opens a case (Crm::AiAgents::Actions), a
# person answers it (Crm::SupportCases::Reply) and the AI tells the customer in
# its own words (Crm::SupportCases::CustomerMessage), once, through
# Crm::Outbound. The case only closes when the message went out; when it did
# not, the case goes back to the team with the reason.
#
#   done          the team solved it: the AI tells the customer, then it closes
#   ask_customer  the team needs something: the AI asks, the case waits for the
#                 customer and comes back when the AI gets the answer
#   escalate      a person takes the conversation (Crm::AiAgents::Handoff)
#   close         closes without telling the customer
#
# Every step is a SupportCaseEvent; the outbound rows of a step use its id.
#
# The team hears about a new case and, when it stays without news, about it
# again every few hours, a few times (reminder_settings, per account).
module Crm::SupportCases
  OUTBOUND_SOURCE = 'ai_case'.freeze
  NOTIFY_OPENED = 'support_case_opened'.freeze
  NOTIFY_STALE = 'support_case_stale'.freeze
  # Reminders of a stalled case: on, every 24 hours, at most 3 times (Configurações da conta).
  REMINDER_DEFAULTS = { enabled: true, interval_hours: 24, max: 3 }.freeze
  REMINDER_INTERVAL_RANGE = (1..168)
  REMINDER_MAX_RANGE = (1..10)
  # The AI writes down at most this many new requests in one case.
  MAX_CUSTOMER_ADDED = 20
  AI_UNAVAILABLE = 'ai_unavailable'.freeze
  CHANNEL_REJECTED = 'channel_rejected'.freeze
  REASONS = %w[
    human_took_over ai_turned_off ai_unavailable messaging_window_closed channel_rejected account_paused contact_opted_out
    contact_blacklisted contact_ai_blocked contact_blocked inbox_disconnected inbox_missing inbox_changed conversation_missing
    module_disabled message_invalid
  ].freeze

  module_function

  # Why the AI cannot tell the customer anything now, or nil. A conversation
  # that was resolved or snoozed still gets the answer: the customer waits for it.
  def delivery_block(conversation)
    conversation_block(conversation) || Crm::SendStop.blocked_reason(conversation) ||
      Crm::Outbound::Delivery.inbox_skip_reason(conversation)
  end

  # A person has the conversation, the AI is blocked for the contact, or no AI agent answers there any more.
  def conversation_block(conversation)
    return 'human_took_over' if conversation.assignee_id.present? || CrmAiHandoff.paused_for?(conversation)
    return CrmContactAiBlock::CODE if Crm::AiAgents.contact_ai_blocked?(conversation)

    'ai_turned_off' unless AccountModules.enabled?(conversation.account, 'ai_agents') && CrmAiAgent.for_conversation(conversation)
  end

  # Checked again by Crm::Outbound::Delivery just before each bubble goes out.
  # The message that announces a person still goes out after that person comes.
  def outbound_skip_reason(outbound, conversation)
    event = SupportCaseEvent.find_by(id: outbound.source_id)
    return 'case_missing' if event.nil?

    event.escalation? ? escalation_block(conversation) : conversation_block(conversation)
  end

  # The message that announces a person ignores who has the conversation, but never goes to spam or a robot.
  def escalation_block(conversation)
    'human_took_over' if CrmAiHandoff.suspected?(conversation)
  end

  # Tells the case how the delivery of its message ended, once no bubble waits.
  def sync_outbound(row)
    return unless row&.source_type == OUTBOUND_SOURCE && !row.queued?

    event = SupportCaseEvent.find_by(id: row.source_id)
    Crm::SupportCases::DeliveryResult.new(event).sync if event
  end

  # A person took the conversation while the answer waited in the queue.
  def cancel_queued(conversation)
    rows = CrmOutboundMessage.queued.where(conversation_id: conversation.id, source_type: OUTBOUND_SOURCE)
    rows.pluck(:source_id).uniq.each do |event_id|
      event = SupportCaseEvent.find_by(id: event_id)
      next if event.nil? || event.escalation?

      event.outbound_rows.queued.update_all(status: CrmOutboundMessage.statuses[:cancelled], error_code: 'human_took_over', # rubocop:disable Rails/SkipsModelValidations
                                            updated_at: Time.current)
      Crm::SupportCases::DeliveryResult.new(event).sync
    end
  end

  # The channel (WhatsApp, for example) refused the message after it was created.
  def message_failed(message)
    event_id = CrmOutboundMessage.where(conversation_id: message.conversation_id, source_type: OUTBOUND_SOURCE, message_id: message.id)
                                 .pick(:source_id)
    event = SupportCaseEvent.find_by(id: event_id) if event_id
    Crm::SupportCases::DeliveryResult.new(event).channel_rejected if event
  end

  # The AI got from the customer what the team had asked for.
  def customer_answered!(support_case, answer)
    support_case.with_lock do
      next false unless support_case.waiting_on == SupportCase::WAITING_CUSTOMER && !support_case.resolved_at?

      support_case.events.create!(kind: SupportCaseEvent::CUSTOMER_ANSWERED, content: answer.to_s.strip.truncate(4000))
      support_case.update!(waiting_on: nil, attention: SupportCase::CUSTOMER_ANSWERED)
    end
  end

  # The customer asked or told something new while the case was open: the AI
  # writes it in the case and the case goes back to "Novos". A case whose answer
  # is on its way to the customer takes nothing: it may close in a moment.
  def customer_added!(support_case, text)
    support_case.with_lock do
      next false if support_case.resolved_at? || support_case.waiting_on == SupportCase::WAITING_DELIVERY
      next false if support_case.events.where(kind: SupportCaseEvent::CUSTOMER_ADDED).count >= MAX_CUSTOMER_ADDED

      support_case.events.create!(kind: SupportCaseEvent::CUSTOMER_ADDED, content: text.to_s.strip.truncate(4000))
      support_case.update!(attention: support_case.attention || SupportCase::CUSTOMER_ADDED)
    end
  end

  # { enabled:, interval_hours:, max: } of the reminders of stalled cases of the account.
  def reminder_settings(account)
    settings = account.settings || {}
    {
      enabled: settings['case_reminder_enabled'] != false,
      interval_hours: setting_in(settings['case_reminder_interval_hours'], REMINDER_INTERVAL_RANGE, :interval_hours),
      max: setting_in(settings['case_reminder_max'], REMINDER_MAX_RANGE, :max)
    }
  end

  def setting_in(value, range, name)
    range.cover?(value) ? value : REMINDER_DEFAULTS[name]
  end

  # The team goes on without the answer of the customer.
  def stop_waiting!(support_case, user)
    support_case.with_lock do
      next false unless support_case.waiting_on == SupportCase::WAITING_CUSTOMER

      support_case.events.create!(kind: SupportCaseEvent::STOPPED_WAITING, user: user)
      support_case.update!(waiting_on: nil)
    end
  end

  def reason_text(code, locale: I18n.locale)
    return if code.blank?

    I18n.t("crm_support_cases.reasons.#{REASONS.include?(code.to_s) ? code : 'other'}", locale: locale)
  end

  def account_locale(account)
    locale = account.locale.to_s
    I18n.locale_available?(locale) ? locale : I18n.default_locale
  end
end
