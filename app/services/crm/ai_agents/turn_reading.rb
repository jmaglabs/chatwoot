# What each agent reads to answer one customer message: the conversation, with the
# audios, photos and PDFs it may read (Crm::AiAgents::Media), and the knowledge base and
# contact memory (Crm::Ai::Context). Agents of the same turn share the photos.
class Crm::AiAgents::TurnReading
  # run: Crm::AiAgents::RunRecorder.
  def initialize(message:, run:)
    @message = message
    @conversation = message.conversation
    @run = run
    @media = {}
    @photos = {}
    @histories = {}
    @contexts = {}
  end

  # Why this agent cannot read what the customer sent (see Crm::AiAgents::Media#problem), or nil.
  def problem(agent)
    media(agent)&.problem
  end

  # Transcribing or opening a PDF takes time: the customer may have written again meanwhile.
  def took_time?(agent)
    media(agent)&.took_time?
  end

  def history(agent)
    @histories[agent.id] ||= Crm::AiAgents::Transcript.call(@conversation, up_to_id: @message.id, media: media(agent))
  end

  # Matched to the recent customer messages. After a transfer, the base is the one of the new agent.
  def context(agent)
    @contexts[agent.id] ||= Crm::Ai::Context.new(conversation: @conversation, agent: agent,
                                                 query: Crm::AiAgents::Prompt.recent_customer_text(history(agent)))
  end

  private

  # nil for an agent that only reads text, unless all it received is a file.
  def media(agent)
    return unless agent.reads_media? || @message.content.blank?

    @media[agent.id] ||= Crm::AiAgents::Media.new(agent: agent, message: @message, run: @run, photos: @photos)
  end
end
