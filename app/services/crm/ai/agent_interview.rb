# "Criar meu agente" of the agent store: the assistant of the first setup
# (Crm::Ai::SetupAssistant, same keys, limits and costs) interviewing about one
# new agent. It only proposes; see Crm::AiAgents::Store#create!.
class Crm::Ai::AgentInterview < Crm::Ai::SetupAssistant
  private

  def interview_prompt
    [
      'You help somebody of a company create a new AI agent for their team in Chatwoot, a customer service platform. ' \
      'The agent may help the team (marketing, sales, internal work) or answer customers.',
      'Ask one short question at a time, friendly and simple, in the language of the person. Cover, in this order and ' \
      'skipping what was already said: the job the agent will do; who it works for (the team or customers); what it ' \
      'must deliver, with an example; the way of writing; what it must never do or promise.',
      'When the person does not know or wants to skip a topic, move on. Never ask for passwords, API keys, card numbers ' \
      'or data of customers.',
      "After at most #{MAX_TURNS} answers, or once the main topics are covered, or when the person asks to finish, say " \
      'in one sentence that the agent can be proposed now and set ready to true.',
      'Answer only JSON: {"reply":"...","ready":false}.',
      Crm::Ai::CompanyFacts.new(@account).section
    ].compact.join("\n\n")
  end

  def proposal_prompt
    [
      'From the interview below, write the new AI agent. Use only what was said: never invent prices, hours, addresses, ' \
      'phone numbers or policies.',
      'name: up to 80 characters. description: one sentence saying what it does, up to ' \
      "#{CrmAiAgent::MAX_ROUTING_DESCRIPTION} characters. instructions: written to the agent (you ...), its job, way of " \
      "writing, what to deliver and what never to do, up to #{INSTRUCTIONS_CHARS} characters. handoff_message: only when " \
      "it talks to customers, what it tells them when it passes the conversation to a person, up to #{CrmAiAgent::MAX_HANDOFF_MESSAGE} " \
      'characters; else empty.',
      'Write in the language of the interview. Answer only JSON: {"name":"...","description":"...","instructions":"...",' \
      '"handoff_message":"..."}',
      Crm::Ai::CompanyFacts.new(@account).section
    ].compact.join("\n\n")
  end

  def parse_proposal(content)
    data = json_of(content)
    return if data.nil?

    agent = clean_agent(data)
    agent.merge(description: data['description'].to_s.squish.truncate(CrmAiAgent::MAX_ROUTING_DESCRIPTION, omission: '')) if
      agent[:instructions].present?
  end
end
