# Reactions of Uazapi, in both directions: https://docs.uazapi.com
module Whatsapp::Qr::Uazapi::Reactions
  def send_reaction(_chat, message_id, emoji)
    message_id(client.post('/message/react', { id: message_id, text: emoji.to_s }))
  end

  # No reactions to messages older than this.
  def reaction_max_age
    7.days
  end

  private

  def reaction_event(message)
    return unless message.is_a?(Hash) && message['messageType'].to_s.casecmp?('ReactionMessage')
    return if message['wasSentByApi'] == true || message['messageid'].blank?

    target = message['reaction'].presence || (message['content'].dig('key', 'ID') if message['content'].is_a?(Hash))
    { 'type' => 'reaction', 'id' => message['messageid'], 'message_id' => target.to_s.split(':').last, 'from_me' => message['fromMe'] == true,
      'emoji' => message['text'].presence, 'reacted_at' => seconds(message['messageTimestamp']) }
  end
end
