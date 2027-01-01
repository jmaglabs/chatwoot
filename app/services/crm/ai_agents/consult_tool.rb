# Tool the model calls to ask a colleague (another AI agent) a question while it
# writes. Unlike Crm::AiAgents::TransferTool, the answer comes back in the same
# call and this agent still writes to the customer (Crm::AiAgents::Consultation).
class Crm::AiAgents::ConsultTool < RubyLLM::Tool
  description 'Ask one AI agent listed under "Colleagues you can ask" a question and get the answer back now. ' \
              'You still write the reply to the customer. Once per customer message.'
  parameter :agent_id, description: 'Id of the colleague, from the list in the instructions'
  parameter :question, description: 'A complete question in your own words: the colleague does not see the conversation'

  def self.tool_name
    'consult_agent'
  end

  attr_reader :colleagues

  def initialize(asker:, colleagues:, consultation:)
    super()
    @asker = asker
    @colleagues = colleagues
    @consultation = consultation
  end

  def execute(agent_id:, question:)
    colleague = @colleagues.find { |item| item.id == agent_id.to_s.strip.to_i }
    @consultation.ask(asker: @asker, colleague: colleague, question: question)
  end

  def prompt_section
    lines = @colleagues.map { |item| "- id #{item.id}: #{item.name}#{": #{item.routing_description}" if item.routing_description.present?}" }
    <<~TEXT.strip
      ## Colleagues you can ask
      These AI agents of the company may know what you do not. Call consult_agent with the id of one and a complete question.
      - At most one question for each customer message. Ask only what your instructions and knowledge base do not answer.
      - When a colleague may know what is missing, ask before you send it to the team or pass the conversation on.
      - The answer comes back at once: write the reply to the customer yourself, now. Do not say that you will ask or asked somebody.
      - What the colleague answers counts as company information. When they do not know, follow your rules about missing information.
      #{lines.join("\n")}
    TEXT
  end
end
