# Calls to the Instagram API, or to the one of a Facebook page, in the name of one inbox. The token goes in the header, so it
# stays out of URLs and logs.
#
#   Instagram::GraphClient.new(channel).get('178...', fields: 'id,caption') # => Hash
#
# Everything that goes wrong is an Instagram::GraphClient::Error, whose message is ready for the team.
class Instagram::GraphClient
  TIMEOUT = 8
  NETWORK_ERRORS = [Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, HTTParty::Error, JSON::ParserError].freeze
  # https://developers.facebook.com/docs/graph-api/guides/error-handling
  KINDS = { 190 => :disconnected, 3 => :permission, 10 => :permission, **(200..299).index_with(:permission),
            **[4, 17, 32, 613, 80_001, 80_002, 80_006].index_with(:rate_limited) }.freeze
  GONE_SUBCODE = 33
  UPLOADS = 'https://rupload.facebook.com/'.freeze

  class Error < StandardError
    attr_reader :kind, :code, :subcode, :http_status, :detail

    # The rest is what Meta answered, for who needs more than the kind (Social::Publishing::Failure).
    def initialize(kind, code: nil, subcode: nil, http_status: nil, detail: nil)
      @kind = kind
      @code = code
      @subcode = subcode
      @http_status = http_status
      @detail = detail
      super(I18n.t("instagram_comments.errors.#{kind}"))
    end
  end

  pattr_initialize :channel, [:timeout]

  def get(path, query = {})
    request(:get, path, query: query)
  end

  def post(path, body = {})
    request(:post, path, body: body.to_json)
  end

  def delete(path, body = nil)
    request(:delete, path, **{ body: body&.to_json }.compact)
  end

  # Meta downloads the file from file_url to the address it gave for the upload. The token goes there, and nowhere else.
  # https://developers.facebook.com/docs/page-stories-api
  def upload(upload_url, file_url)
    raise Error, :refused unless upload_url.to_s.start_with?(UPLOADS)

    call(:post, upload_url, headers: { 'Authorization' => "OAuth #{channel.access_token}", 'file_url' => file_url })
  end

  private

  def request(method, path, options = {})
    headers = { 'Authorization' => "Bearer #{channel.access_token}", 'Content-Type' => 'application/json' }
    call(method, "#{channel.base_uri}/#{path}", headers: headers, **options)
  end

  def call(method, url, **)
    response = HTTParty.public_send(method, url, timeout: timeout || TIMEOUT, **)
    data = response.parsed_response
    refuse(response) unless response.success? && data.is_a?(Hash) && data['error'].blank?
    data
  rescue *NETWORK_ERRORS => e
    Rails.logger.warn("[Instagram] no answer: #{e.class}")
    raise Error, :no_answer
  end

  def refuse(response)
    data = response.parsed_response
    code, subcode, message = (data['error'] if data.is_a?(Hash)).to_h.values_at('code', 'error_subcode', 'message')
    Rails.logger.warn("[Instagram] refused: HTTP #{response.code} code #{code} subcode #{subcode}")
    kind = code == 100 && subcode == GONE_SUBCODE ? :gone : KINDS.fetch(code, :refused)
    channel.authorization_error! if kind == :disconnected
    raise Error.new(kind, code: code, subcode: subcode, http_status: response.code, detail: message)
  end
end
