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
    return Crm::Chatbots::Runner.new(run).reply!(@message) if run
    return if !Crm::Chatbots.in_charge?(@conversation) || handled?

    chatbot = Crm::Chatbots::Triggers.new(@conversation, texts).chatbot
    chatbot ? start(chatbot) : pass_on
  end

  private

  # People split what they want in several messages: "oi", "qual o preço?"
  def texts
    read = CrmChatbotRun.where(conversation_id: @conversation.id).maximum(:last_message_id).to_i
    messages = @conversation.messages.incoming.where(private: false, id: (read + 1)..@message.id, created_at: (@message.created_at - BURST)..)
    messages.order(:id).pluck(:content).compact_blank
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
