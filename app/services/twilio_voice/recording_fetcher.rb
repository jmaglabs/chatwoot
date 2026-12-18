# Downloads the MP3 of a call recording from Twilio with the inbox API key, so agents can listen
# without the file or the credentials leaving the server. Nothing is stored here.
# The URL is built from the RecordingSid (never from a URL sent in a callback).
class TwilioVoice::RecordingFetcher
  class Error < StandardError; end

  API_HOST = 'api.twilio.com'.freeze
  MAX_REDIRECTS = 2
  TIMEOUT = 15

  # `part`: 0 for the first recording, 1 for the one after a transfer, and so on.
  def initialize(call, part: 0)
    @recording_sid = call.recording_sids[part] unless part.negative?
    @channel = call.channel
  end

  def fetch
    raise Error, 'no_recording' unless TwilioVoice::StatusUpdate::RECORDING_SID.match?(@recording_sid.to_s)

    get(URI("https://#{API_HOST}/2010-04-01/Accounts/#{@channel.account_sid}/Recordings/#{@recording_sid}.mp3"))
  end

  private

  def get(uri, redirects = 0)
    response = request(uri)
    case response
    when Net::HTTPSuccess then response.body
    when Net::HTTPRedirection then follow(uri, response['location'], redirects)
    else raise Error, "twilio_http_#{response.code}"
    end
  rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, OpenSSL::SSL::SSLError, Errno::ECONNREFUSED => e
    raise Error, e.class.name
  end

  def follow(uri, location, redirects)
    target = URI.join(uri.to_s, location.to_s)
    raise Error, 'bad_redirect' if redirects >= MAX_REDIRECTS || target.scheme != 'https'

    get(target, redirects + 1)
  end

  # The API key goes only to api.twilio.com; a redirect to Twilio's media storage is already signed.
  def request(uri)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.open_timeout = TIMEOUT
    http.read_timeout = TIMEOUT
    req = Net::HTTP::Get.new(uri)
    req.basic_auth(@channel.api_key_sid, @channel.api_key_secret) if uri.host == API_HOST
    http.request(req)
  end
end
