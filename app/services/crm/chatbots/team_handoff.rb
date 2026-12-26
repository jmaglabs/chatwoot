# Passes a conversation that waited for a chatbot to the team. With the AI
# agents module on it also shows in Atendimento and keeps the AI
# quiet there, like every other handoff.
module Crm::Chatbots::TeamHandoff
  def self.call(conversation, chatbot:)
    if AccountModules.enabled?(conversation.account, 'ai_agents')
      Crm::AiAgents::Handoff.new(agent: nil, conversation: conversation, reason: 'chatbot', summary: chatbot.name).perform
    end
    conversation.bot_handoff! if conversation.pending? && !Conversations::PendingRule.passed_to_team?(conversation)
  end
end
