# What the engine does for real: messages through Crm::Outbound and changes in
# the conversation and its contact.
class Crm::Chatbots::LiveWorld
  attr_reader :now

  def initialize(run, now: Time.current)
    @run = run
    @now = now
    @conversation = run.conversation
  end

  def account
    @run.account
  end

  # Queues one message and returns the id of its last bubble. With the
  # WhatsApp window closed only the template of the block can go out; without
  # one the chatbot waits for the customer (OnHold).
  def say(text, options: nil, media: nil, template: nil)
    return say_template(template) unless @conversation.can_reply?

    content = Crm::Chatbots::Template.render(text, @conversation)
    content, payload = Crm::Chatbots::Choices.present(content, options, @conversation.inbox.channel) if options
    blob = media.is_a?(Hash) ? Crm::Chatbots::Media.blob(@run.chatbot, media['blob_id']) : nil
    return if content.blank? && blob.nil?

    last_id(message_rows(content, payload || {}, blob))
  end

  # False when the question was dropped on the way to the customer.
  def reached?(outbound_id)
    return true if outbound_id.nil?

    row = CrmOutboundMessage.find_by(id: outbound_id)
    row.nil? || row.queued? || row.sent?
  end

  def rule?(rule)
    Crm::Chatbots::Rules.new(@conversation).met?(rule)
  end

  # An action that cannot be done any more (the label or the stage was deleted)
  # does not stop the flow.
  def act(action)
    case action['type']
    when 'set_field' then save_field(action['field'], new_value(action))
    when 'remove_label' then remove_label(action['label'])
    when 'set_team' then change_team(action['team_id'])
    when 'start_followup' then start_followup(action['followup_id'])
    else Crm::Followups::ActionExecutor.new(@run, action.merge('kind' => action['type'])).call
    end
  rescue Crm::Followups::ActionExecutor::ActionError => e
    Rails.logger.info("[Crm::Chatbots] run #{@run.id}: #{action['type']} skipped (#{e.message.truncate(60)})")
  end

  def save_field(field, value)
    Crm::Chatbots::Fields.new(@conversation).save(field, value)
  end

  # Another chatbot of the inbox that the customer called by a keyword.
  def chatbot_for(texts)
    Crm::Chatbots::Triggers.new(@conversation, texts).by_keyword&.id
  end

  # The run goes on in another live chatbot of the account.
  def open_chatbot(chatbot_id)
    chatbot = CrmChatbot.live.find_by(id: chatbot_id, account_id: @run.account_id)
    return if chatbot.nil?

    @run.chatbot = chatbot
    @run.version = chatbot.published_version
    Crm::Chatbots::Flow.new(@run.version.flow)
  end

  def default_error(block)
    key = block['type'] == 'menu' ? 'menu' : block['answer_type']
    Crm::AiAgents.in_account_language(account) { I18n.t("crm_chatbots.not_understood.#{key}") }
  end

  private

  # WhatsApp sends an audio without its caption: the text goes first, alone.
  def message_rows(content, payload, blob)
    return enqueue(content, payload) if blob.nil?

    attachment = payload.merge('attachment' => { 'blob_id' => blob.id })
    return enqueue(content, attachment) unless content.present? && Crm::Chatbots::Media.file_type(blob.content_type) == 'audio'

    enqueue(content, payload) + enqueue('', attachment)
  end

  def say_template(template)
    params = sendable_template(template)
    raise Crm::Chatbots::Engine::OnHold if params.nil?

    last_id(enqueue(template['content'], { 'template_params' => params }))
  end

  # The template of this inbox, still approved, with every value filled for this customer.
  def sendable_template(template)
    return unless template.is_a?(Hash) && template['inbox_id'] == @conversation.inbox_id

    channel = @conversation.inbox.channel
    params = template['template_params']
    return unless channel.is_a?(Channel::Whatsapp) && Whatsapp::TemplateCompleteness.complete?(channel, params)

    values = render_values(params['processed_params'])
    params.merge('processed_params' => values, 'content_mode' => 'raw_template') unless blank_value?(values)
  end

  def render_values(value)
    case value
    when Hash then value.transform_values { |item| render_values(item) }
    when Array then value.map { |item| render_values(item) }
    when String then Crm::Chatbots::Template.render(value, @conversation)
    else value
    end
  end

  # WhatsApp refuses a template with an empty value (a customer without an email, say).
  def blank_value?(value)
    case value
    when Hash then value.values.any? { |item| blank_value?(item) }
    when Array then value.any? { |item| blank_value?(item) }
    else value.is_a?(String) && value.blank?
    end
  end

  def enqueue(content, payload)
    Crm::Outbound.enqueue(conversation: @conversation, content: content, payload: payload,
                          source_type: Crm::Chatbots::OUTBOUND_SOURCE, source_id: @run.id)
  end

  def last_id(rows)
    raise Crm::Chatbots::Engine::CannotSend if rows.all?(&:skipped?)

    rows.last.id
  end

  def new_value(action)
    value = action['value']
    value.is_a?(String) ? Crm::Chatbots::Template.render(value, @conversation) : value
  end

  # Only the team: an agent assigned here would stop the chatbot (a person took over).
  def change_team(team_id)
    team = Team.find_by(id: team_id, account_id: @run.account_id)
    @conversation.update!(team: team) if team && @conversation.team_id != team.id
  end

  # An off follow-up, one already running here or the module off: nothing starts.
  def start_followup(followup_id)
    followup = CrmFollowupFlow.find_by(id: followup_id, account_id: @run.account_id)
    Crm::Followups::Starter.start(flow: followup, conversation: @conversation, reason: Crm::Chatbots::FOLLOWUP_START_REASON) if followup
  end

  def remove_label(label)
    return unless @conversation.label_list.include?(label)

    @conversation.update!(label_list: @conversation.label_list - [label])
  end
end
