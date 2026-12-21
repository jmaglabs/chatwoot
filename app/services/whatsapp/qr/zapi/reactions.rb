# Reactions of Z-API, in both directions.
# https://developer.z-api.io/message/send-message-reaction
module Whatsapp::Qr::Zapi::Reactions
  def send_reaction(chat, message_id, emoji)
    body = { phone: number_for(chat), messageId: message_id }
    response = emoji ? client.post('/send-reaction', body.merge(reaction: emoji)) : client.post('/send-remove-reaction', body)
    message_id(response)
  end

  private

  # The echo of our own API sends is not a new reaction. The time makes the id one per change.
  def reaction_event(payload)
    reaction = payload['reaction']
    return unless reaction.is_a?(Hash) && reaction['referencedMessage'].is_a?(Hash)
    return if payload['messageId'].blank? || (payload['fromMe'] == true && payload['fromApi'] == true)

    time = reaction['time'].presence || payload['momment']
    { 'type' => 'reaction', 'id' => "#{payload['messageId']}:#{time}", 'message_id' => reaction['referencedMessage']['messageId'],
      'from_me' => payload['fromMe'] == true, 'emoji' => reaction['value'].presence, 'reacted_at' => seconds(time) }
  end
end
