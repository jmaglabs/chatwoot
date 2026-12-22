# Forecast of one place from MET Norway Locationforecast 2.0 ("complete": it also has the
# minimum and maximum of each 6 hours), shared by every account that chose the same place.
#
# Terms (https://api.met.no/doc/TermsOfService and the Locationforecast documentation):
# - identifying User-Agent; coordinates with at most 4 decimals;
# - never ask again before the Expires header, and an identical request at most every 30 minutes
#   in the Nordic region or every 3 hours elsewhere;
# - after that, ask with If-Modified-Since: 304 keeps the stored forecast.
# Stored in Redis for 12 hours; when MET does not answer, the stored forecast is used while it lasts.
class Integrations::WeatherForecast::Client
  ENDPOINT = 'https://api.met.no/weatherapi/locationforecast/2.0/complete'.freeze
  NORDIC_INTERVAL = 30.minutes
  WORLD_INTERVAL = 3.hours
  STORE_TTL = 12.hours
  LOCK_TTL = 15

  Forecast = Data.define(:data, :fetched_at)

  def self.fetch(latitude:, longitude:)
    new(latitude: latitude, longitude: longitude).fetch
  end

  def initialize(latitude:, longitude:)
    @latitude = Integrations::WeatherForecast.round_coordinate(latitude)
    @longitude = Integrations::WeatherForecast.round_coordinate(longitude)
  end

  def fetch
    entry = read_entry
    return to_forecast(entry) if entry && Time.current < Time.zone.parse(entry['refresh_at'])
    # Someone else is asking MET right now: the stored forecast is enough.
    return to_forecast(entry) if entry && !take_lock

    refresh(entry)
  ensure
    release_lock
  end

  def cache_key
    "weather_forecast:met:v1:#{@latitude}:#{@longitude}"
  end

  private

  def refresh(entry)
    headers = { 'Accept-Encoding' => 'gzip' }
    headers['If-Modified-Since'] = entry['last_modified'] if entry&.dig('last_modified').present?
    response = Integrations::WeatherForecast.http_get(request_url, headers)

    case response
    when Net::HTTPNotModified
      write_entry(entry.merge('refresh_at' => refresh_at(response).iso8601))
    when Net::HTTPSuccess
      write_entry(new_entry(response))
    else
      raise Integrations::WeatherForecast::UnavailableError, "HTTP #{response.code}"
    end
  rescue Integrations::WeatherForecast::UnavailableError, JSON::ParserError, Zlib::Error => e
    raise Integrations::WeatherForecast::UnavailableError, e.message if entry.nil?

    Rails.logger.warn("[weather_forecast] using stored forecast for #{cache_key}: #{e.message}")
    to_forecast(entry)
  end

  def new_entry(response)
    data = JSON.parse(decoded_body(response))
    raise Integrations::WeatherForecast::UnavailableError, 'no timeseries' unless data.dig('properties', 'timeseries').is_a?(Array)

    {
      'data' => data,
      'last_modified' => response['Last-Modified'],
      'fetched_at' => Time.current.iso8601,
      'refresh_at' => refresh_at(response).iso8601
    }
  end

  def decoded_body(response)
    body = response.body.to_s
    return body unless response['Content-Encoding'].to_s.downcase.include?('gzip')

    Zlib::GzipReader.new(StringIO.new(body)).read
  end

  def refresh_at(response)
    minimum = Time.current + (nordic? ? NORDIC_INTERVAL : WORLD_INTERVAL)
    expires = begin
      Time.httpdate(response['Expires'].to_s)
    rescue ArgumentError
      nil
    end
    [minimum, expires].compact.max
  end

  # Region where MET updates every hour (Nordic countries and nearby seas).
  def nordic?
    @latitude.between?(53, 72) && @longitude.between?(-12, 35)
  end

  def request_url
    "#{ENDPOINT}?lat=#{@latitude}&lon=#{@longitude}"
  end

  def read_entry
    raw = Redis::Alfred.get(cache_key)
    raw.present? ? JSON.parse(raw) : nil
  rescue JSON::ParserError
    nil
  end

  def write_entry(entry)
    Redis::Alfred.set(cache_key, entry.to_json, ex: STORE_TTL.to_i)
    to_forecast(entry)
  end

  def to_forecast(entry)
    Forecast.new(data: entry['data'], fetched_at: Time.zone.parse(entry['fetched_at']))
  end

  def lock_key
    "#{cache_key}:lock"
  end

  def take_lock
    @lock_token = SecureRandom.hex(8)
    Redis::Alfred.set(lock_key, @lock_token, nx: true, ex: LOCK_TTL) || (@lock_token = nil)
  end

  def release_lock
    Redis::Alfred.delete_if_equals(lock_key, @lock_token) if @lock_token
  end
end
