# "Previsão do tempo": the city of the account and the forecast shown in the Visão geral.
#
# - show / update / cities: administrators only (cities searches Nominatim, one request per second).
# - forecast: every user of the account (whoever sees the Visão geral sees the card). Without the
#   integration it answers { enabled: false } and the page shows only the greeting.
# The browser never calls the weather or map services: only this server does, with a cache.
class Api::V1::Accounts::Integrations::WeatherForecastController < Api::V1::Accounts::Integrations::BaseController
  APP_ID = Integrations::WeatherForecast::APP_ID
  SETTING_KEYS = %w[city_name region country country_code latitude longitude timezone].freeze

  requires_account_module :integrations, except: [:forecast]
  before_action :check_admin_authorization?, except: [:forecast]

  def show
    render json: settings_payload(hook)
  end

  def update
    record = hook || Current.account.hooks.new(app_id: APP_ID)
    city = city_settings
    return render_error('city_required') if city.nil? && city_needed?(record)

    record.settings = city if city
    record.status = enabled_param? ? 'enabled' : 'disabled'
    record.save!
    render json: settings_payload(record)
  end

  def cities
    geocoder = Integrations::WeatherForecast::Geocoder.new(params[:q], language: geocoder_language)
    return render_error('query_too_short') unless geocoder.valid_query?

    render json: { payload: geocoder.search }
  rescue Integrations::WeatherForecast::BusyError
    render_error('busy', status: :too_many_requests)
  rescue Integrations::WeatherForecast::UnavailableError
    render_error('unavailable', status: :service_unavailable)
  end

  def forecast
    active = active_hook
    return render json: { enabled: false } if active.nil?

    settings = active.settings
    result = Integrations::WeatherForecast::Client.fetch(latitude: settings['latitude'], longitude: settings['longitude'])
    render json: { enabled: true, city: city_payload(settings), fetched_at: result.fetched_at.iso8601 }
      .merge(Integrations::WeatherForecast::Summary.new(result.data, timezone: settings['timezone']).as_json)
  rescue Integrations::WeatherForecast::UnavailableError
    render json: { enabled: true, error: 'unavailable', city: city_payload(settings) }, status: :service_unavailable
  end

  private

  def hook
    @hook ||= Current.account.hooks.find_by(app_id: APP_ID)
  end

  def active_hook
    return unless AccountModules.enabled?(Current.account, 'integrations')

    found = Current.account.hooks.find_by(app_id: APP_ID, status: :enabled)
    found if found&.settings&.dig('latitude').present?
  end

  def update_params
    params.require(:weather_forecast).permit(:enabled, city: [:name, :region, :country, :country_code, :latitude, :longitude, :timezone])
  end

  def enabled_param?
    ActiveModel::Type::Boolean.new.cast(update_params[:enabled])
  end

  # Turning on, creating or changing the city needs a valid city; turning off does not.
  def city_needed?(record)
    enabled_param? || record.new_record? || update_params.key?(:city)
  end

  # The city picked on the page, checked again here; nil when it is missing or invalid.
  def city_settings
    city = update_params[:city]
    return if city.blank? || city[:name].to_s.squish.blank?

    latitude = Float(city[:latitude])
    longitude = Float(city[:longitude])
    return unless latitude.between?(-90, 90) && longitude.between?(-180, 180)

    city_place(city).merge(
      'latitude' => Integrations::WeatherForecast.round_coordinate(latitude),
      'longitude' => Integrations::WeatherForecast.round_coordinate(longitude),
      'timezone' => city_timezone(city, latitude, longitude)
    ).compact
  rescue ArgumentError, TypeError
    nil
  end

  def city_place(city)
    {
      'city_name' => city[:name].to_s.squish.first(80),
      'region' => city[:region].to_s.squish.first(80).presence,
      'country' => city[:country].to_s.squish.first(80).presence,
      'country_code' => city[:country_code].to_s.upcase.first(2).presence
    }
  end

  def city_timezone(city, latitude, longitude)
    chosen = city[:timezone].to_s
    return chosen if Integrations::WeatherForecast::TimezoneGuess.valid?(chosen)

    Integrations::WeatherForecast::TimezoneGuess.guess(country_code: city[:country_code], latitude: latitude, longitude: longitude) ||
      'America/Sao_Paulo'
  end

  def geocoder_language
    I18n.locale.to_s.tr('_', '-').presence || 'pt-BR'
  end

  def city_payload(settings)
    return if settings.blank?

    { name: settings['city_name'], region: settings['region'], country: settings['country'], country_code: settings['country_code'] }
  end

  def settings_payload(record)
    settings = record&.settings || {}
    {
      configured: record.present?,
      enabled: record.present? && record.enabled?,
      city: settings['latitude'].present? ? settings.slice(*SETTING_KEYS) : nil,
      timezones: Integrations::WeatherForecast::TimezoneGuess.zones_for(settings['country_code']),
      updated_at: record&.updated_at
    }
  end

  def render_error(code, status: :unprocessable_entity)
    render json: { error: code, message: I18n.t("errors.weather_forecast.#{code}") }, status: status
  end
end
