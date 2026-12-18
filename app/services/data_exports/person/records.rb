# O que a conta guarda sobre a pessoa fora das mensagens. Cada método devolve
# linhas com uma lista fechada de campos: token, segredo, dado de outro cliente e
# dado de agente além do nome nunca entram.
class DataExports::Person::Records
  # Texto livre da equipe. Sai só com a opção "incluir anotações internas".
  INTERNAL_SECTIONS = %i[notes reminders support_cases ai_handoffs knowledge_suggestions].freeze
  SECTIONS = %i[channels lead_marks lead_forms ad_clicks conversion_events opt_outs tasks calls video_calls satisfaction_surveys
                campaigns follow_ups scheduled_messages ai_memories ai_handoffs notes reminders support_cases knowledge_suggestions].freeze
  # Nestes canais o ID da pessoa no canal serve de credencial do chat: não sai.
  PRIVATE_SOURCE_CHANNELS = %w[Channel::WebWidget Channel::Api].freeze
  SECRET_KEY = /token|secret|password|hash|signature|hmac/i

  attr_reader :contact

  def initialize(contact, include_internal:)
    @contact = contact
    @include_internal = include_internal
  end

  def person
    contact.slice(:id, :name, :middle_name, :last_name, :email, :phone_number, :identifier, :contact_type, :location, :country_code,
                  :blocked, :created_at, :last_activity_at).merge(
                    'company' => contact.company&.name, 'labels' => contact.label_list.to_a, 'responsible' => responsible,
                    'custom_attributes' => contact.custom_attributes,
                    'additional_attributes' => without_secrets(contact.additional_attributes)
                  ).symbolize_keys
  end

  def sections
    (SECTIONS - omitted_sections).index_with { |name| send(name) }
  end

  def omitted_sections
    @include_internal ? [] : INTERNAL_SECTIONS
  end

  def conversations
    @conversations ||= Conversation.where(account_id: contact.account_id, contact_id: contact.id)
  end

  # Gravações da Twilio ficam no provedor da ligação; o Chatwoot só guarda o número dela.
  def recordings
    linked(TwilioVoiceCall).where.not(recording_sid: [nil, '']).order(:id).pluck(:display_id, :created_at)
  end

  # Ligações do WhatsApp com gravação ou transcrição, guardadas no Chatwoot.
  def captured_calls
    linked(WhatsappVoiceCall).includes(:agent).select { |call| call.capture_states.any? }
  end

  private

  def responsible
    CrmContactOwner.find_by(account_id: contact.account_id, contact_id: contact.id)&.user&.available_name
  end

  def owned(model)
    model.where(account_id: contact.account_id, contact_id: contact.id).order(:id)
  end

  def in_conversations(model)
    model.where(conversation_id: conversations.select(:id)).order(:id)
  end

  # Ligado ao contato, ou a uma conversa dele sem contato gravado.
  def linked(model)
    scope = model.where(account_id: contact.account_id)
    scope.where(contact_id: contact.id).or(scope.where(contact_id: nil, conversation_id: conversations.select(:id))).order(:id)
  end

  def channels
    contact.contact_inboxes.includes(:inbox).order(:id).map do |record|
      channel = record.inbox&.channel_type.to_s
      source_id = record.source_id unless PRIVATE_SOURCE_CHANNELS.include?(channel)
      { inbox: record.inbox&.name, channel: channel.demodulize.underscore, source_id: source_id, created_at: record.created_at }
    end
  end

  def lead_marks
    owned(CrmLeadMark).includes(:marked_by, :unmarked_by).map do |mark|
      { active: mark.active, origin: mark.origin, origin_name: mark.origin_name, marked_at: mark.marked_at,
        marked_by: mark.marked_by&.available_name, unmarked_at: mark.unmarked_at, unmarked_by: mark.unmarked_by&.available_name }
    end
  end

  def lead_forms
    owned(CrmLeadSourceEvent).includes(:lead_source).map do |event|
      { created_at: event.created_at, source: event.lead_source&.name, status: event.status,
        submitted_values: without_secrets(event.payload_excerpt) }
    end
  end

  def ad_clicks
    linked(CrmAdClick).includes(:ad, :message).map do |click|
      { clicked_at: click.clicked_at, headline: click.ad&.headline, platform: click.ad&.platform, source_url: click.ad&.source_url,
        click_id: click.ctwa_clid || google_click_id(click.message) }
    end
  end

  # Kept only in the message (Crm::Ads::LinkAttribution).
  def google_click_id(message)
    message&.ad_referral&.values_at(*CrmAdLinkClick::CLICK_IDS)&.compact&.first
  end

  # Eventos enviados à Meta: mostra com quem o dado foi compartilhado.
  def conversion_events
    linked(CrmConversionEvent).map do |event|
      { shared_with: 'Meta', event: event.meta_event, event_time: event.event_time, value: event.value&.to_s, currency: event.currency,
        matched_by: event.match_type, status: event.status, sent_at: event.sent_at, click_id: event.ctwa_clid }
    end
  end

  def opt_outs
    owned(CrmContactOptOut).map { |record| { created_at: record.created_at, reason: record.reason, keyword: record.keyword } } +
      owned(WhatsappMarketingPreference.opted_out).map { |record| { created_at: record.changed_at, reason: 'whatsapp_marketing', keyword: nil } }
  end

  def tasks
    linked(CrmTask).includes(:funnel, :stage, :assignee).map do |task|
      { title: task.title, funnel: task.funnel&.name, stage: task.stage&.name, priority: task.priority,
        **task_value(task), description: (task.description if @include_internal), responsible: task.assignee&.available_name,
        due_at: task.due_at, closed_at: task.closed_at, created_at: task.created_at }
    end
  end

  def task_value(task)
    task.value_cents ? { value: format('%.2f', task.value_cents / 100.0), currency: task.currency } : {}
  end

  def calls
    twilio = linked(TwilioVoiceCall).includes(:agent, :conversation).map do |call|
      call_row(call, 'twilio').merge(from_number: call.from_number, to_number: call.to_number, recorded: call.recording_sid.present?)
    end
    whatsapp = linked(WhatsappVoiceCall).includes(:agent, :conversation).map do |call|
      call_row(call, 'whatsapp')
    end
    (twilio + whatsapp).sort_by { |row| row[:created_at] }
  end

  def call_row(call, provider)
    { call_number: call.display_id, provider: provider, direction: call.direction, status: call.status, conversation: call.conversation&.display_id,
      created_at: call.created_at, answered_at: call.answered_at, ended_at: call.ended_at, duration_seconds: call.duration_seconds,
      agent: call.agent&.available_name }
  end

  def video_calls
    in_conversations(ConversationVideoCall).includes(:conversation, :created_by).map do |call|
      { call_number: call.display_id, conversation: call.conversation.display_id, created_at: call.created_at, status: call.status,
        person_joined_at: call.guest_joined_at, ended_at: call.ended_at, agent: call.created_by&.available_name }
    end
  end

  def satisfaction_surveys
    owned(CsatSurveyResponse).includes(:conversation).map do |survey|
      { conversation: survey.conversation&.display_id, created_at: survey.created_at, rating: survey.rating,
        feedback: survey.feedback_message, review_notes: (survey.csat_review_notes if @include_internal) }
    end
  end

  def campaigns
    linked(CrmCampaignRecipient).includes(:campaign).map do |recipient|
      { campaign: recipient.campaign&.name, status: recipient.status, created_at: recipient.created_at, updated_at: recipient.updated_at }
    end
  end

  def follow_ups
    linked(CrmFollowupRun).includes(:flow).map do |run|
      { flow: run.flow&.name, status: run.status, created_at: run.created_at, ended_at: run.ended_at }
    end
  end

  # As já enviadas viraram mensagem e saem na conversa.
  def scheduled_messages
    in_conversations(CrmOutboundMessage.where.not(status: :sent)).includes(:conversation).map do |message|
      { conversation: message.conversation.display_id, content: message.content, status: message.status, scheduled_at: message.scheduled_at,
        created_at: message.created_at }
    end
  end

  def ai_memories
    owned(CrmContactMemory).map { |memory| { content: memory.content, source: memory.source, created_at: memory.created_at } }
  end

  def ai_handoffs
    in_conversations(CrmAiHandoff).includes(:conversation).map do |handoff|
      { conversation: handoff.conversation.display_id, reason: handoff.reason, status: handoff.status, summary: handoff.summary,
        created_at: handoff.created_at }
    end
  end

  def notes
    owned(Note).includes(:user).map { |note| { content: note.content, agent: note.user&.available_name, created_at: note.created_at } }
  end

  def reminders
    in_conversations(ConversationReminder).includes(:conversation, :user).map do |reminder|
      { conversation: reminder.conversation.display_id, note: reminder.note, remind_at: reminder.remind_at, status: reminder.status,
        agent: reminder.user&.available_name, created_at: reminder.created_at }
    end
  end

  def support_cases
    in_conversations(SupportCase).includes(:conversation, :events).map do |record|
      { conversation: record.conversation.display_id, title: record.title, details: record.details, resolution: record.resolution,
        history: record.events.map { |event| [event.content, event.customer_text].compact.join("\n") }.compact_blank.join("\n\n").presence,
        status: record.status, created_at: record.created_at, resolved_at: record.resolved_at }
    end
  end

  def knowledge_suggestions
    owned(CrmKnowledgeSuggestion).map do |suggestion|
      { title: suggestion.title, content: suggestion.content, status: suggestion.status, created_at: suggestion.created_at }
    end
  end

  def without_secrets(value)
    case value
    when Hash then value.reject { |key, _| key.to_s.match?(SECRET_KEY) }.transform_values { |item| without_secrets(item) }
    when Array then value.map { |item| without_secrets(item) }
    else value
    end
  end
end
