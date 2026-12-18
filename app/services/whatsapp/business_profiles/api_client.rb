# Writes to the WhatsApp business profile at Meta with the inbox access token, which stays on the server.
#
#   POST /<PHONE_NUMBER_ID>/whatsapp_business_profile   profile fields and the picture handle
#   GET  /debug_token and GET /app                      the Meta app that owns the token
#   POST /<APP_ID>/uploads, then POST /upload:<ID>      Resumable Upload API, returns the picture handle
#
# https://developers.facebook.com/documentation/business-messaging/whatsapp/business-profiles
# https://developers.facebook.com/docs/graph-api/guides/upload
class Whatsapp::BusinessProfiles::ApiClient
  # `message` is ready for the screen, in the user's language. `kind` is the one of Whatsapp::MetaError.
  class Error < StandardError
    attr_reader :kind

    def initialize(message, kind: nil)
      super(message)
      @kind = kind
    end
  end

  BASE_URI = 'https://graph.facebook.com'.freeze
  TIMEOUT = 10
  NETWORK_ERRORS = [Timeout::Error, SocketError, SystemCallError, EOFError, OpenSSL::SSL::SSLError].freeze
  # "... must be at most 139 characters long", the only reason we can explain in our own words.
  MAX_LENGTH_PATTERN = /(\d+)\s+char/i

  def initialize(channel, api_version: Whatsapp::HealthService.api_version)
    @channel = channel
    @api_version = api_version
    @access_token = channel.provider_config['api_key']
  end

  def update_profile(fields)
    response = request(:post, "#{@channel.provider_config['phone_number_id']}/whatsapp_business_profile",
                       headers: bearer.merge('Content-Type' => 'application/json'),
                       body: { messaging_product: 'whatsapp', **fields }.to_json)
    error = Whatsapp::MetaError.track(@channel, response)
    return if error.nil? && success_body?(response)

    raise_error('update_profile', response, error, 'refused')
  end

  # Returns the handle that goes in `profile_picture_handle`.
  def upload_picture(data, content_type)
    session_id = create_upload_session(data, content_type)
    response = request(:post, session_id, headers: oauth.merge('file_offset' => '0', 'Content-Type' => content_type), body: data)
    value_from(response, 'h') || raise_upload_error('upload_picture', response)
  end

  private

  def create_upload_session(data, content_type)
    response = request(:post, "#{app_id}/uploads", headers: oauth, query: {
                         file_name: "profile.#{content_type == 'image/png' ? 'png' : 'jpg'}", file_length: data.bytesize, file_type: content_type
                       })
    session_id = value_from(response, 'id')
    session_id&.start_with?('upload:') ? session_id : raise_upload_error('create_upload_session', response)
  end

  # Embedded Signup tokens belong to the app configured in Super Admin; a pasted token tells its own app.
  def app_id
    embedded_app_id = GlobalConfigService.load('WHATSAPP_APP_ID', '') if @channel.provider_config['source'] == 'embedded_signup'
    embedded_app_id.presence || app_id_from_debug_token || app_id_from_app_node ||
      raise(Error.new(I18n.t('whatsapp_business_profile.errors.picture_app_missing'), kind: :app_missing))
  end

  def app_id_from_debug_token
    response = request(:get, 'debug_token', headers: bearer, query: { input_token: @access_token })
    data = response.parsed_response['data'] if success_body?(response)
    numeric_id(data['app_id']) if data.is_a?(Hash)
  end

  def app_id_from_app_node
    numeric_id(value_from(request(:get, 'app', headers: bearer, query: { fields: 'id' }), 'id'))
  end

  def numeric_id(value)
    value.to_s[/\A\d+\z/]
  end

  def request(method, path, **)
    HTTParty.public_send(method, "#{BASE_URI}/#{@api_version}/#{path}", timeout: TIMEOUT, **)
  rescue *NETWORK_ERRORS => e
    Rails.logger.warn("[WHATSAPP PROFILE] network error channel_id=#{@channel.id} error_class=#{e.class.name}")
    raise Error.new(I18n.t('whatsapp_meta_errors.network'), kind: :network)
  end

  def success_body?(response)
    response.success? && response.parsed_response.is_a?(Hash)
  end

  def value_from(response, key)
    response.parsed_response[key].presence if success_body?(response)
  end

  def raise_upload_error(step, response)
    raise_error(step, response, Whatsapp::MetaError.from_response(response), 'picture_upload')
  end

  # Token, permission and limit problems are explained by Whatsapp::MetaError; a refused value says which one and why.
  def raise_error(step, response, error, refused_key)
    error ||= Whatsapp::MetaError.new(nil)
    Rails.logger.warn("[WHATSAPP PROFILE] #{step} failed channel_id=#{@channel.id} http_status=#{response.code} #{error.log_details}")
    message = error.kind == :parameter ? refused_message(response, error, refused_key) : error.user_message(@channel)
    raise Error.new(message, kind: error.kind)
  end

  def refused_message(response, error, refused_key)
    max_length = error.raw_message[MAX_LENGTH_PATTERN, 1] if refused_key == 'refused'
    return I18n.t('whatsapp_business_profile.errors.too_long', count: max_length) if max_length

    # Only the text Meta writes for people; the technical one goes to the log.
    reason = response.parsed_response.dig('error', 'error_user_msg').to_s.gsub(Whatsapp::MetaError::TOKEN_PATTERN, '').squish.truncate(200)
    return I18n.t("whatsapp_business_profile.errors.#{refused_key}") if reason.blank?

    I18n.t("whatsapp_business_profile.errors.#{refused_key}_with_reason", reason: reason)
  end

  def bearer
    { 'Authorization' => "Bearer #{@access_token}" }
  end

  def oauth
    { 'Authorization' => "OAuth #{@access_token}" }
  end
end
