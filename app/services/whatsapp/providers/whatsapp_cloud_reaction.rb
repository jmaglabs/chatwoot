# Reactions of the team on the WhatsApp Cloud provider, used by MessageReactions::SendService. Apart from
# send_message on purpose: a reaction is not a message of the conversation.
module Whatsapp::Providers::WhatsappCloudReaction
  REACTION_TIMEOUT = 8
  REACTION_NETWORK_ERRORS = [Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, HTTParty::Error].freeze

  def supports_reactions?
    true
  end

  def reaction_status_by_webhook?
    true
  end

  # emoji nil removes the reaction. Returns the id of the reaction; its "sent" or "failed" comes by webhook.
  # https://developers.facebook.com/documentation/business-messaging/whatsapp/messages/reaction-messages
  def send_reaction(identifier, message_id, emoji)
    response = post_reaction(identifier, message_id, emoji)
    error = Whatsapp::MetaError.track(whatsapp_channel, response)
    reaction_id = response.parsed_response.dig('messages', 0, 'id') if error.nil? && response.parsed_response.is_a?(Hash)
    return reaction_id if reaction_id.present?

    error ||= Whatsapp::MetaError.from_response(response)
    Rails.logger.warn("[WhatsApp Cloud] reaction refused: HTTP #{response.code} #{error.log_details}")
    raise MessageReactions::Refused, Whatsapp::ReactionErrorText.text(whatsapp_channel, error)
  rescue *REACTION_NETWORK_ERRORS => e
    Rails.logger.warn("[WhatsApp Cloud] reaction not sent: #{e.class}")
    raise MessageReactions::Refused, I18n.t('whatsapp_meta_errors.network')
  end

  private

  def post_reaction(identifier, message_id, emoji)
    HTTParty.post(
      "#{phone_id_path('v24.0')}/messages",
      headers: api_headers, timeout: REACTION_TIMEOUT,
      body: { messaging_product: 'whatsapp', recipient_type: 'individual', **recipient_params(identifier), **messaging_account_params,
              type: 'reaction', reaction: { message_id: message_id, emoji: emoji.to_s } }.to_json
    )
  end
end
