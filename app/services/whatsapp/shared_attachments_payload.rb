# Location and contacts messages of the WhatsApp Cloud API, from the attachment.
# https://developers.facebook.com/docs/whatsapp/cloud-api/messages/location-messages
# https://developers.facebook.com/docs/whatsapp/cloud-api/messages/contacts-messages
class Whatsapp::SharedAttachmentsPayload
  def initialize(message)
    @attachment = message.attachments.first
    @meta = @attachment&.meta || {}
  end

  def applicable?
    @attachment.present? && (@attachment.location? || @attachment.contact?)
  end

  def payload
    @attachment.location? ? { type: 'location', location: location } : { type: 'contacts', contacts: [contact] }
  end

  private

  def location
    {
      latitude: coordinate(@attachment.coordinates_lat), longitude: coordinate(@attachment.coordinates_long),
      name: @meta['name'], address: @meta['address']
    }.compact
  end

  # Plain decimals: a tiny number would turn into scientific notation with to_s.
  def coordinate(value)
    format('%.7f', value)
  end

  def contact
    {
      name: { formatted_name: @meta.values_at('firstName', 'lastName').compact.join(' '),
              first_name: @meta['firstName'], last_name: @meta['lastName'] }.compact,
      # Without wa_id WhatsApp shows "Invite" instead of "Message".
      phones: [{ phone: @attachment.fallback_title, wa_id: @meta['waId'] }.compact],
      emails: (@meta['email'] && [{ email: @meta['email'] }]),
      org: (@meta['company'] && { company: @meta['company'] })
    }.compact
  end
end
