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

  # Queues one message and returns the id of its last bubble.
  def say(text, options: nil)
    raise Crm::Chatbots::Engine::OnHold unless @conversation.can_reply?

    content = Crm::Chatbots::Template.render(text, @conversation)
    content, payload = Crm::Chatbots::Choices.present(content, options, @conversation.inbox.channel) if options
    return if content.blank?

    rows = Crm::Outbound.enqueue(conversation: @conversation, content: content, payload: payload,
                                 source_type: Crm::Chatbots::OUTBOUND_SOURCE, source_id: @run.id)
    raise Crm::Chatbots::Engine::CannotSend if rows.all?(&:skipped?)

    rows.last.id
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

  def new_value(action)
    value = action['value']
    value.is_a?(String) ? Crm::Chatbots::Template.render(value, @conversation) : value
  end

  def remove_label(label)
    return unless @conversation.label_list.include?(label)

    @conversation.update!(label_list: @conversation.label_list - [label])
  end
end
