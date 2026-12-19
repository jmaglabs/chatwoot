# Private note that tells the people of the inbox that one agent passed the conversation to another.
module Crm::AiAgents::TransferNote
  def self.add(conversation, from:, to:, summary:)
    text = Crm::AiAgents.in_account_language(conversation.account) do
      I18n.t('crm_ai_agents.transfer.note', from: from.name, to: to.name, summary: summary.to_s.strip.presence || '-')
    end
    Messages::MessageBuilder.new(from.agent_bot, conversation, { content: text, private: true, message_type: :outgoing }).perform
  end
end
