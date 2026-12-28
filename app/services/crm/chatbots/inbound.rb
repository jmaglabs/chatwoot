# Who takes a customer message in an inbox with chatbots.
class Crm::Chatbots::Inbound
  BURST = 1.minute

  def initialize(message)
    @message = message
    @conversation = message.conversation
  end

  def perform
    run = Crm::Chatbots.run_for(@conversation)
    return without_module(run) unless AccountModules.enabled?(@conversation.account, 'chatbots')
    return reply(run) if run
    return if !Crm::Chatbots.in_charge?(@conversation) || handled?

    chatbot = wanted_chatbot
    chatbot ? start(chatbot) : pass_on
  end

  private

  def reply(run)
    chatbot = tapped_chatbot(run)
    return Crm::Chatbots::Runner.new(run).reply!(@message) unless chatbot

    Crm::Chatbots::Runner.new(run).cancel!('other_chosen')
    start(chatbot)
  end

  # The fixed menu of the page is always at hand: a tap on it leaves the question in progress when a chatbot has those
  # words as its keyword. The same tap read again (the job ran twice) changes nothing.
  def tapped_chatbot(run)
    return unless @message.content_attributes['profile_tap'] && run.last_message_id.to_i < @message.id && Crm::Chatbots.in_charge?(@conversation)

    Crm::Chatbots::Triggers.new(@conversation, [@message.content]).by_keyword
  end

  def wanted_chatbot
    messages = burst.to_a
    texts = messages.filter_map { |message| Crm::Chatbots.words_of(message) }
    stories = messages.filter_map { |message| Crm::Chatbots.story_trigger(message) }
    Crm::Chatbots::Triggers.new(@conversation, texts, stories: stories).chatbot
  end

  # People split what they want in several messages: "oi", "qual o preço?"
  def burst
    read = CrmChatbotRun.where(conversation_id: @conversation.id).maximum(:last_message_id).to_i
    messages = @conversation.messages.incoming.where(private: false, id: (read + 1)..@message.id, created_at: (@message.created_at - BURST)..)
    messages.order(:id)
  end

  # A run that already read this message ended: the same job ran twice.
  def handled?
    CrmChatbotRun.exists?(conversation_id: @conversation.id, last_message_id: @message.id..)
  end

  def start(chatbot)
    Crm::Chatbots::Runner.start(chatbot: chatbot, conversation: @conversation, message: @message)
  end

  # No chatbot wants this message: the AI agents answer or the team does
  # (always the team for a contact with the AI blocked).
  def pass_on
    if AccountModules.enabled?(@conversation.account, 'ai_agents') && Crm::AiAgents.active_for_inbox?(@conversation.inbox) &&
       !Crm::AiAgents.contact_ai_blocked?(@conversation)
      Crm::AiAgents::MessageJob.perform_later(@message.id)
    else
      @conversation.bot_handoff!
    end
  end

  # The account lost the Chatbot module in the middle of a flow.
  def without_module(run)
    return if run.nil?

    Crm::Chatbots::Runner.new(run).cancel!('module_off')
    pass_on
  end
end
