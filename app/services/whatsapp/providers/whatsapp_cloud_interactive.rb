# Interactive sends of the WhatsApp Cloud provider: Flows ("Enviar Flow") and
# "Solicitar pagamento" (order_details), plus locations and contacts. Kept apart to hold the service small.
module Whatsapp::Providers::WhatsappCloudInteractive
  private

  # WhatsApp Flow chosen with "Enviar Flow" (Whatsapp::Flows::SendService).
  def send_flow_message(phone_number, message, flow)
    return flow.fail_unavailable! unless flow.sendable?

    send_interactive_payload(phone_number, message, flow.payload)
  end

  def send_interactive_payload(phone_number, message, interactive)
    send_typed_payload(phone_number, message, { type: 'interactive', interactive: interactive })
  end

  def send_typed_payload(phone_number, message, payload)
    body = { messaging_product: 'whatsapp', context: whatsapp_reply_context(message), **recipient_params(phone_number),
             **messaging_account_params, **payload }.compact
    url = "#{phone_id_path(GlobalConfigService.load('WHATSAPP_API_VERSION', 'v22.0'))}/messages"
    process_response(HTTParty.post(url, headers: api_headers, body: body.to_json), message)
  end
end
