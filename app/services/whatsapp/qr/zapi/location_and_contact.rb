# /send-location and /send-contact of Z-API.
module Whatsapp::Qr::Zapi::LocationAndContact
  # Title and address are required; the coordinates go as text.
  def send_location(chat, location)
    body = { phone: number_for(chat), title: location.title, address: location.address_line, latitude: location.latitude_text,
             longitude: location.longitude_text }
    message_id(client.post('/send-location', body, timeout: Whatsapp::Qr::Client::SEND_TIMEOUT))
  end

  # Only name and phone: the API has no field for e-mail or company.
  def send_contact(chat, contact)
    body = { phone: number_for(chat), contactName: contact.full_name, contactPhone: number_for(contact.phone) }
    message_id(client.post('/send-contact', body, timeout: Whatsapp::Qr::Client::SEND_TIMEOUT))
  end
end
