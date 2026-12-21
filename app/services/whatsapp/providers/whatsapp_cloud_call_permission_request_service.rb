# Free-form call permission request (JMAG Labs fork): an interactive message with Meta's
# "Permitir ligações" button. Needs an open customer service window; Meta limits it to
# 1 request per 24 hours and 2 per 7 days for each customer.
class Whatsapp::Providers::WhatsappCloudCallPermissionRequestService < Whatsapp::Providers::BaseService
  def self.perform(whatsapp_channel, identifier, message)
    new(whatsapp_channel: whatsapp_channel).perform(identifier, message)
  end

  def perform(identifier, message)
    response = HTTParty.post(
      "#{phone_id_path}/messages",
      headers: api_headers,
      body: {
        messaging_product: 'whatsapp',
        recipient_type: 'individual',
        **recipient_params(identifier), **messaging_account_params,
        type: 'interactive',
        interactive: {
          type: 'call_permission_request',
          action: { name: 'call_permission_request' },
          body: { text: message.outgoing_content }
        }
      }.to_json
    )

    process_response(response, message)
  end

  private

  def phone_id_path
    api_version = GlobalConfigService.load('WHATSAPP_API_VERSION', 'v22.0')
    base_url = ENV.fetch('WHATSAPP_CLOUD_BASE_URL', 'https://graph.facebook.com')
    "#{base_url}/#{api_version}/#{whatsapp_channel.provider_config['phone_number_id']}"
  end

  def api_headers
    { 'Authorization' => "Bearer #{whatsapp_channel.provider_config['api_key']}", 'Content-Type' => 'application/json' }
  end

  # Known calling errors (request limit, permanent permission already given...) in the account language.
  def error_message(response)
    error = Whatsapp::MetaError.from_response(response)
    return Whatsapp::VoiceCalls::MetaErrorText.text(error.code, error.raw_message, whatsapp_channel.account) if error.code.present?

    response.parsed_response.dig('error', 'message') if response.parsed_response.is_a?(Hash)
  end
end
