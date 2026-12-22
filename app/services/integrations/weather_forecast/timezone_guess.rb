# Time zone of a place from its country and coordinates, without another service: among the
# zones of the country (tzinfo-data), the one whose main city is nearest. The administrator can
# pick another zone of the country on the settings page.
module Integrations::WeatherForecast::TimezoneGuess
  module_function

  # Zone identifiers of a country (ISO 3166 alpha-2), in tzinfo order; [] when unknown.
  def zones_for(country_code)
    country(country_code)&.zone_identifiers || []
  end

  def guess(country_code:, latitude:, longitude:)
    zones = country(country_code)&.zone_info || []
    return zones.first&.identifier if zones.size <= 1

    zones.min_by { |zone| distance_squared(zone, Float(latitude), Float(longitude)) }.identifier
  end

  def valid?(identifier)
    identifier.present? && TZInfo::Timezone.all_identifiers.include?(identifier)
  end

  def country(country_code)
    code = country_code.to_s.upcase
    return if code.blank?

    TZInfo::Country.get(code)
  rescue TZInfo::InvalidCountryCode
    nil
  end

  def distance_squared(zone, latitude, longitude)
    lat = zone.latitude.to_f
    lon_delta = (zone.longitude.to_f - longitude) * Math.cos(latitude * Math::PI / 180)
    ((lat - latitude)**2) + (lon_delta**2)
  end
end
