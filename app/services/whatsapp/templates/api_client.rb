# Creates, edits and deletes message templates at Meta with the inbox token, which stays on the server (JMAG Labs fork).
#
#   POST   /<WABA_ID>/message_templates                       create (never replaces a template)
#   POST   /<WABA_ID>/upsert_message_templates                edit an authentication template (replaces it by name and language)
#   POST   /<TEMPLATE_ID>                                     edit: components (and category when not approved)
#   DELETE /<WABA_ID>/message_templates?name=&hsm_id=         delete one template (one language)
#   POST   /<APP_ID>/uploads, then POST /upload:<SESSION_ID>   Resumable Upload API: sample file of a media header
#
# https://developers.facebook.com/documentation/business-messaging/whatsapp/templates/template-management
# https://developers.facebook.com/docs/graph-api/guides/upload
class Whatsapp::Templates::ApiClient
  # `message` is ready for the screen, in the user's language. `kind` is the one of Whatsapp::MetaError.
  class Error < StandardError
    attr_reader :kind

    def initialize(message, kind: nil)
      super(message)
      @kind = kind
    end
  end

  TIMEOUT = 30
  NETWORK_ERRORS = [Timeout::Error, SocketError, SystemCallError, EOFError, OpenSSL::SSL::SSLError].freeze
  # Meta's subcode when a template with this name already exists in this language.
  DUPLICATE_NAME_SUBCODE = 2_388_024

  def initialize(channel)
    @channel = channel
  end

  # { 'id' => ..., 'status' => 'PENDING', 'category' => 'UTILITY' }
  def create(payload)
    response = request(:post, "#{waba_id}/message_templates", body: payload.to_json, headers: json_headers)
    parsed(response, 'create')
  end

  # Only for editing: upsert replaces the template that has this name and language. One language at a time here.
  def upsert_authentication(payload)
    body = payload.except(:language).merge(languages: [payload[:language]])
    result = parsed(request(:post, "#{waba_id}/upsert_message_templates", body: body.to_json, headers: json_headers), 'update')
    Array(result['data']).first || result
  end

  def update(template_id, components:, category: nil)
    body = { components: components, category: category }.compact
    parsed(request(:post, template_id.to_s, body: body.to_json, headers: json_headers), 'update')
  end

  def delete(name:, template_id:)
    parsed(request(:delete, "#{waba_id}/message_templates", query: { name: name, hsm_id: template_id }), 'delete')
  end

  # Returns the handle that goes in header_handle.
  def upload_sample(data, content_type, file_name)
    session = parsed(request(:post, "#{app_id}/uploads", headers: oauth,
                                                         query: { file_name: file_name, file_length: data.bytesize, file_type: content_type }),
                     'upload_session')
    session_id = session['id'].to_s
    raise Error.new(I18n.t('whatsapp_templates.errors.sample_upload'), kind: :generic) unless session_id.start_with?('upload:')

    handle = parsed(request(:post, session_id, headers: oauth.merge('file_offset' => '0', 'Content-Type' => content_type), body: data),
                    'upload_sample')['h']
    handle.presence || raise(Error.new(I18n.t('whatsapp_templates.errors.sample_upload'), kind: :generic))
  end

  private

  def request(method, path, **options)
    extra_headers = options.delete(:headers) || bearer
    HTTParty.public_send(method, "#{base_url}/#{path}", **options, headers: extra_headers, timeout: TIMEOUT)
  rescue *NETWORK_ERRORS => e
    Rails.logger.warn("[WHATSAPP TEMPLATES] network error channel_id=#{@channel.id} error_class=#{e.class.name}")
    raise Error.new(I18n.t('whatsapp_meta_errors.network'), kind: :network)
  end

  def parsed(response, step)
    error = track(response)
    return response.parsed_response if error.nil? && response.parsed_response.is_a?(Hash)

    error ||= Whatsapp::MetaError.new(nil)
    Rails.logger.warn("[WHATSAPP TEMPLATES] #{step} failed channel_id=#{@channel.id} http_status=#{response.code} #{error.log_details}")
    raise Error.new(user_message(response, error), kind: error.kind)
  end

  # Only the inbox access token marks the inbox (a separate template token says nothing about it).
  def track(response)
    return Whatsapp::MetaError.track(@channel, response) if token == @channel.provider_config['api_key']

    Whatsapp::MetaError.from_response(response) unless response.success?
  end

  # A refused template says why, in the text Meta writes for people; the technical text goes to the log only.
  def user_message(response, error)
    return I18n.t('whatsapp_templates.errors.duplicate_name') if error.subcode == DUPLICATE_NAME_SUBCODE
    return error.user_message(@channel) unless error.kind == :parameter

    reason = meta_reason(response)
    reason.present? ? I18n.t('whatsapp_templates.errors.refused_with_reason', reason: reason) : I18n.t('whatsapp_templates.errors.refused')
  end

  def meta_reason(response)
    body = response.parsed_response
    return unless body.is_a?(Hash)

    text = body.dig('error', 'error_user_msg').presence || body.dig('error', 'error_user_title')
    text.to_s.gsub(Whatsapp::MetaError::TOKEN_PATTERN, '').squish.truncate(300)
  end

  # Embedded Signup tokens belong to the app set in Super Admin; a pasted token tells its own app.
  def app_id
    embedded_app_id = GlobalConfigService.load('WHATSAPP_APP_ID', '') if @channel.provider_config['source'] == 'embedded_signup'
    embedded_app_id.presence || app_id_from_debug_token || app_id_from_app_node ||
      raise(Error.new(I18n.t('whatsapp_templates.errors.sample_app_missing'), kind: :app_missing))
  end

  def app_id_from_debug_token
    response = request(:get, 'debug_token', query: { input_token: token })
    data = response.parsed_response['data'] if response.success? && response.parsed_response.is_a?(Hash)
    data['app_id'].to_s[/\A\d+\z/] if data.is_a?(Hash)
  end

  def app_id_from_app_node
    response = request(:get, 'app', query: { fields: 'id' })
    response.parsed_response['id'].to_s[/\A\d+\z/] if response.success? && response.parsed_response.is_a?(Hash)
  end

  def waba_id
    id = @channel.provider_config['business_account_id']
    raise Error.new(I18n.t('whatsapp_templates.errors.waba_missing'), kind: :generic) if id.blank?

    id
  end

  def base_url
    "#{ENV.fetch('WHATSAPP_CLOUD_BASE_URL', 'https://graph.facebook.com')}/#{GlobalConfigService.load('WHATSAPP_API_VERSION', 'v22.0')}"
  end

  # Template management needs whatsapp_business_management, which the template token has.
  def token
    @channel.template_access_token
  end

  def bearer
    { 'Authorization' => "Bearer #{token}" }
  end

  def json_headers
    bearer.merge('Content-Type' => 'application/json')
  end

  def oauth
    { 'Authorization' => "OAuth #{token}" }
  end
end
