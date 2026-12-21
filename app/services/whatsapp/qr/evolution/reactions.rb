# Reactions of the Evolution API, in both directions.
# https://doc.evolution-api.com/v2/api-reference/message-controller/send-reaction
module Whatsapp::Qr::Evolution::Reactions
  def send_reaction(chat, message_id, emoji)
    body = { key: { id: message_id, remoteJid: jid_for(chat), fromMe: false }, reaction: emoji.to_s }
    message_id(client.post("/message/sendReaction/#{escape(instance)}", body))
  end

  private

  def reaction_event(data)
    key = data['key']
    reaction = data.dig('message', 'reactionMessage') if data['message'].is_a?(Hash)
    return unless key.is_a?(Hash) && key['id'].present? && reaction.is_a?(Hash) && reaction['key'].is_a?(Hash)

    { 'type' => 'reaction', 'id' => key['id'], 'message_id' => reaction['key']['id'], 'from_me' => key['fromMe'] == true,
      'emoji' => reaction['text'].presence, 'reacted_at' => seconds(data['messageTimestamp']) }
  end
end
