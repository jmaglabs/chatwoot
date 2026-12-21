# Sends a location or a contact with the Telegram method of its kind.
# https://core.telegram.org/bots/api#sendlocation, #sendvenue and #sendcontact
class Telegram::SendSharedAttachmentService
  pattr_initialize [:message!, :shared!]

  # Telegram message id, or nil when it failed.
  def perform
    method, params = request
    response = HTTParty.post("#{channel.telegram_api_url}/#{method}", body: { **chat_params, **params }.compact)
    return response.parsed_response['result']['message_id'] if response.success?

    channel.process_error(message, response)
    nil
  end

  private

  def request
    return ['sendContact', contact] unless shared.location?

    coordinates = { latitude: shared.latitude_text, longitude: shared.longitude_text }
    return ['sendLocation', coordinates] unless shared.name || shared.address

    # A location has no text on Telegram; a venue has, and requires both.
    ['sendVenue', { **coordinates, title: shared.title, address: shared.address_line }]
  end

  # E-mail and company only fit in the vCard.
  def contact
    { phone_number: shared.phone, first_name: shared.first_name, last_name: shared.last_name,
      vcard: (shared.vcard if shared.email || shared.company) }
  end

  def chat_params
    { chat_id: channel.chat_id(message), business_connection_id: channel.business_connection_id(message),
      reply_to_message_id: channel.reply_to_message_id(message) }
  end

  def channel
    @channel ||= message.inbox.channel
  end
end
