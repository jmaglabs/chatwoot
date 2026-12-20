# "Digitando…" for the customer on the WhatsApp Cloud provider, used by
# Crm::AiAgents::CustomerTyping. Kept apart to hold the service small.
module Whatsapp::Providers::WhatsappCloudTyping
  TYPING_TIMEOUT = 5

  # Meta shows "typing…" for up to 25 s or until the next message, and marks the
  # customer's message as read (blue ticks): the API has no typing without it.
  # https://developers.facebook.com/docs/whatsapp/cloud-api/typing-indicators
  def send_typing_indicator(_source_id, last_incoming_source_id)
    return false if last_incoming_source_id.blank?

    response = HTTParty.post(
      "#{phone_id_path}/messages",
      headers: api_headers, timeout: TYPING_TIMEOUT,
      body: { messaging_product: 'whatsapp', status: 'read', message_id: last_incoming_source_id,
              typing_indicator: { type: 'text' } }.to_json
    )
    Rails.logger.warn("[WhatsApp Cloud] typing indicator refused: HTTP #{response.code}") unless response.success?
    response.success?
  end
end
