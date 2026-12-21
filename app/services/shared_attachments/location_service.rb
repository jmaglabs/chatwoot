# Sends one location: coordinates, with an optional name and address.
class SharedAttachments::LocationService < SharedAttachments::BaseService
  MAX_NAME = 100
  MAX_ADDRESS = 255

  def perform
    ensure_sendable!(SharedAttachments::LOCATION)
    raise_error('name_too_long', max: MAX_NAME) if name.length > MAX_NAME
    raise_error('address_too_long', max: MAX_ADDRESS) if address.length > MAX_ADDRESS

    create_message!(
      file_type: :location, coordinates_lat: coordinate(:latitude, 90), coordinates_long: coordinate(:longitude, 180),
      # Same text as a received location; the parts stay in meta for the channel.
      fallback_title: [name, address].compact_blank.join(', ').first(255).presence,
      meta: { name: name.presence, address: address.presence }.compact
    )
  end

  private

  def coordinate(key, limit)
    value = Float(@params[key].to_s, exception: false)
    raise_error('coordinates_invalid') unless value&.between?(-limit, limit)
    value
  end

  def name
    @name ||= @params[:name].to_s.squish
  end

  def address
    @address ||= @params[:address].to_s.squish
  end
end
