# The reaction of the team to a message of the customer on Instagram, used by MessageReactions::SendService.
# https://developers.facebook.com/docs/instagram-platform/instagram-api-with-instagram-login/messaging-api
class Instagram::SendReactionService
  TIMEOUT = 8
  NETWORK_ERRORS = [Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, HTTParty::Error].freeze
  EXPIRED_TOKEN = 190

  pattr_initialize [:channel!]

  # emoji nil removes the reaction. Instagram gives it no id and says nothing more about it later.
  def perform(identifier, message_id, emoji)
    response = HTTParty.post("#{channel.base_uri}/#{channel.instagram_id}/messages",
                             headers: { 'Content-Type' => 'application/json' }, query: { access_token: channel.access_token },
                             body: payload(identifier, message_id, emoji).to_json, timeout: TIMEOUT)
    refuse(response) unless response.success? && error(response).blank?
  rescue *NETWORK_ERRORS => e
    Rails.logger.warn("[Instagram] reaction not sent: #{e.class}")
    raise MessageReactions::Refused, I18n.t('message_reactions.errors.no_answer', channel: 'Instagram')
  end

  private

  def payload(identifier, message_id, emoji)
    reaction = { message_id: message_id }
    reaction[:reaction] = emoji if emoji
    { recipient: { id: identifier }, sender_action: emoji ? 'react' : 'unreact', payload: reaction }
  end

  def error(response)
    response.parsed_response['error'] if response.parsed_response.is_a?(Hash)
  end

  def refuse(response)
    code = error(response).try(:[], 'code')
    Rails.logger.warn("[Instagram] reaction refused: HTTP #{response.code} code #{code}")
    channel.authorization_error! if code == EXPIRED_TOKEN
    raise MessageReactions::Refused, I18n.t("message_reactions.errors.#{code == EXPIRED_TOKEN ? 'disconnected' : 'refused'}", channel: 'Instagram')
  end
end
