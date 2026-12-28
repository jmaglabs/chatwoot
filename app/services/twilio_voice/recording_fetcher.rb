# Downloads the MP3 of a call recording from Twilio with the inbox API key, without the credentials leaving the server.
# Used to keep our copy (TwilioVoice::RecordingDownloadJob) and to listen while that copy does not exist
# (TwilioVoice::RecordingReader).
# The URL is built from the RecordingSid (never from a URL sent in a callback).
class TwilioVoice::RecordingFetcher
  class Error < StandardError; end

  API_HOST = 'api.twilio.com'.freeze
  MAX_REDIRECTS = 2
  MAX_SIZE = 200.megabytes
  TIMEOUT = 15
  NETWORK_ERRORS = [
    Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, Net::ProtocolError, Net::HTTPBadResponse
  ].freeze

  # `part`: 0 for the first recording, 1 for the one after a transfer, and so on.
  def initialize(call, part: 0)
    @recording_sid = call.recording_sids[part] unless part.negative?
    @channel = call.channel
  end

  # The whole MP3 in memory.
  def fetch
    file = download
    file.read
  ensure
    file&.close!
  end

  # The MP3 in a temporary file, written as it arrives. Whoever calls it closes the file.
  def download
    raise Error, 'no_recording' unless TwilioVoice::StatusUpdate::RECORDING_SID.match?(@recording_sid.to_s)

    get(URI("https://#{API_HOST}/2010-04-01/Accounts/#{@channel.account_sid}/Recordings/#{@recording_sid}.mp3"))
  end

  private

  def get(uri, redirects = 0)
    location = nil
    file = request(uri) do |response|
      case response
      when Net::HTTPSuccess then save(response)
      when Net::HTTPRedirection then (location = response['location']) && nil
      else raise Error, "twilio_http_#{response.code}"
      end
    end
    file || follow(uri, location, redirects)
  rescue *NETWORK_ERRORS => e
    raise Error, e.class.name
  end

  def follow(uri, location, redirects)
    target = URI.join(uri.to_s, location.to_s)
    raise Error, 'bad_redirect' if redirects >= MAX_REDIRECTS || target.scheme != 'https'

    get(target, redirects + 1)
  rescue URI::Error
    raise Error, 'bad_redirect'
  end

  # Net::HTTP ends quietly when the connection drops in the middle: the size tells a whole file from a cut one.
  def save(response)
    file = Tempfile.new(['twilio-recording', '.mp3'], binmode: true)
    response.read_body do |chunk|
      file.write(chunk)
      raise Error, 'too_large' if file.size > MAX_SIZE
    end
    raise Error, 'incomplete' unless file.size.positive? && file.size == (response.content_length || file.size)

    file.tap(&:rewind)
  rescue StandardError
    file&.close!
    raise
  end

  # The API key goes only to api.twilio.com; a redirect to Twilio's media storage is already signed.
  # Returns what the block returns.
  def request(uri)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.open_timeout = TIMEOUT
    http.read_timeout = TIMEOUT
    req = Net::HTTP::Get.new(uri, 'Accept-Encoding' => 'identity')
    req.basic_auth(@channel.api_key_sid, @channel.api_key_secret) if uri.host == API_HOST
    result = nil
    http.request(req) { |response| result = yield(response) }
    result
  end
end
