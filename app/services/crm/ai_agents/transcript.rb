# The last public messages of a conversation as the model reads them, oldest
# first. up_to_id: ignores what came after that message.
class Crm::AiAgents::Transcript
  LIMIT = 20
  MESSAGE_CHARS = 2_000

  def self.call(conversation, up_to_id: nil)
    scope = conversation.messages.where(private: false, message_type: %i[incoming outgoing]).where.not(content: [nil, ''])
    scope = scope.where(id: ..up_to_id) if up_to_id
    scope.reorder(id: :desc).limit(LIMIT).to_a.reverse.map do |message|
      { role: message.incoming? ? 'user' : 'assistant', content: message.content.to_s.truncate(MESSAGE_CHARS) }
    end
  end
end
