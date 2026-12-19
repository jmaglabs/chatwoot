# The last public messages of a conversation as the model reads them, oldest
# first. up_to_id: ignores what came after that message. media: Crm::AiAgents::Media,
# for an agent that also reads the audios and the photos of the customer.
class Crm::AiAgents::Transcript
  LIMIT = 20
  MESSAGE_CHARS = 2_000

  def self.call(conversation, up_to_id: nil, media: nil)
    return media.messages.map { |message| media.item(message) || item(message) } if media

    messages(conversation, up_to_id) { |scope| scope.where.not(content: [nil, '']) }.map { |message| item(message) }
  end

  def self.messages(conversation, up_to_id)
    scope = yield conversation.messages.where(private: false, message_type: %i[incoming outgoing])
    scope = scope.where(id: ..up_to_id) if up_to_id
    scope.reorder(id: :desc).limit(LIMIT).to_a.reverse
  end

  def self.item(message)
    { role: message.incoming? ? 'user' : 'assistant', content: message.content.to_s.truncate(MESSAGE_CHARS) }
  end
  private_class_method :item
end
