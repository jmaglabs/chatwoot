# Namespace of the "Previsão do tempo" (weather forecast) integration.
#
# Sources, both free, without a key and allowed for commercial use:
# - forecast: MET Norway Locationforecast 2.0 (https://api.met.no), data under CC BY 4.0 / NLOD 2.0;
#   the terms ask for an identifying User-Agent, caching (Expires / If-Modified-Since) and at most
#   4 decimals in the coordinates;
# - city search: Nominatim / OpenStreetMap (https://nominatim.org), data under ODbL; at most 1 request
#   per second for the whole application, an identifying User-Agent, cached results, no autocomplete.
# The browser never calls them: only this server does.
module Integrations::WeatherForecast
  APP_ID = 'weather_forecast'.freeze
  DEFAULT_USER_AGENT = 'JMAGLabsChatwoot/1.0 github.com/jmaglabs/chatwoot'.freeze
  OPEN_TIMEOUT = 3
  READ_TIMEOUT = 5

  class Error < StandardError; end
  # The provider did not answer in time, refused or sent something unusable.
  class UnavailableError < Error; end
  # Another city search ran less than a second ago (Nominatim limit).
  class BusyError < Error; end

  module_function

  # Overridable per server; must name the app and a contact (site or email).
  def user_agent
    ENV.fetch('WEATHER_FORECAST_USER_AGENT', '').strip.presence || DEFAULT_USER_AGENT
  end

  # GET with short timeouts. Returns the Net::HTTPResponse; network errors become UnavailableError.
  def http_get(url, headers = {})
    uri = URI.parse(url)
    request = Net::HTTP::Get.new(uri)
    { 'User-Agent' => user_agent, 'Accept' => 'application/json' }.merge(headers).each { |key, value| request[key] = value }
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https', open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) do |http|
      http.request(request)
    end
  rescue Timeout::Error, SocketError, IOError, SystemCallError, OpenSSL::SSL::SSLError => e
    raise UnavailableError, e.class.name
  end

  # MET Norway asks for no more than 4 decimals (5+ decimals get 403).
  def round_coordinate(value)
    Float(value).round(4)
  end
end
