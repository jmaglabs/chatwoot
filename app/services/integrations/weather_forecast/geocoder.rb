# City search for the settings page, through Nominatim (OpenStreetMap).
#
# Usage policy (https://operations.osmfoundation.org/policies/nominatim/): one request per second
# at most for the whole application, an identifying User-Agent, results cached, and no search as
# you type (the page only searches when the administrator asks).
class Integrations::WeatherForecast::Geocoder
  ENDPOINT = 'https://nominatim.openstreetmap.org/search'.freeze
  CACHE_TTL = 7.days.to_i
  THROTTLE_KEY = 'weather_forecast:nominatim:slot'.freeze
  MAX_RESULTS = 6
  MIN_QUERY = 2
  MAX_QUERY = 100
  PLACE_KEYS = %w[city town village municipality hamlet suburb].freeze

  def self.search(query, language: 'pt-BR')
    new(query, language: language).search
  end

  def initialize(query, language: 'pt-BR')
    @query = query.to_s.squish.first(MAX_QUERY)
    @language = language.to_s.presence || 'pt-BR'
  end

  def valid_query?
    @query.length >= MIN_QUERY
  end

  def search
    return [] unless valid_query?

    cached = Redis::Alfred.get(cache_key)
    return JSON.parse(cached) if cached

    results = fetch
    Redis::Alfred.set(cache_key, results.to_json, ex: CACHE_TTL)
    results
  end

  private

  def cache_key
    "weather_forecast:geocode:v1:#{@language}:#{Digest::SHA256.hexdigest(@query.downcase)}"
  end

  def fetch
    take_slot!
    response = Integrations::WeatherForecast.http_get("#{ENDPOINT}?#{request_params.to_query}", 'Accept-Language' => @language)
    raise Integrations::WeatherForecast::UnavailableError, "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

    Array(JSON.parse(response.body)).filter_map { |item| build_result(item) }.uniq { |item| item.values_at('name', 'region', 'country_code') }
  rescue JSON::ParserError
    raise Integrations::WeatherForecast::UnavailableError, 'invalid json'
  end

  def request_params
    { q: @query, format: 'jsonv2', addressdetails: 1, limit: MAX_RESULTS, featureType: 'settlement', 'accept-language': @language }
  end

  # One request per second for every server process: waits once, then gives up.
  def take_slot!
    return if Redis::Alfred.set(THROTTLE_KEY, '1', nx: true, ex: 1)

    sleep 1.05
    return if Redis::Alfred.set(THROTTLE_KEY, '1', nx: true, ex: 1)

    raise Integrations::WeatherForecast::BusyError, 'busy'
  end

  def build_result(item)
    address = item['address'] || {}
    name = place_name(item, address)
    return if name.blank? || item['lat'].blank? || item['lon'].blank?

    place(name, address).merge(coordinates(item, address['country_code'].to_s.upcase))
  rescue ArgumentError, TypeError
    nil
  end

  def place_name(item, address)
    PLACE_KEYS.lazy.map { |key| address[key] }.find(&:present?) || item['name']
  end

  def place(name, address)
    {
      'name' => name.to_s.first(80),
      'region' => address['state'].to_s.first(80).presence,
      'country' => address['country'].to_s.first(80).presence,
      'country_code' => address['country_code'].to_s.upcase.presence
    }
  end

  def coordinates(item, country_code)
    latitude = Integrations::WeatherForecast.round_coordinate(item['lat'])
    longitude = Integrations::WeatherForecast.round_coordinate(item['lon'])
    guess = Integrations::WeatherForecast::TimezoneGuess
    {
      'latitude' => latitude,
      'longitude' => longitude,
      'timezone' => guess.guess(country_code: country_code, latitude: latitude, longitude: longitude),
      'timezones' => guess.zones_for(country_code)
    }
  end
end
