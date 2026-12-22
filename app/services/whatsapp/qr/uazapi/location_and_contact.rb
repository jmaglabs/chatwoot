# /send/location and /send/contact of Uazapi.
module Whatsapp::Qr::Uazapi::LocationAndContact
  def send_location(chat, location)
    body = { number: number_for(chat), name: location.name, address: location.address, latitude: location.latitude,
             longitude: location.longitude }.compact
    message_id(client.post('/send/location', body, timeout: Whatsapp::Qr::Client::SEND_TIMEOUT))
  end

  def send_contact(chat, contact)
    body = { number: number_for(chat), fullName: contact.full_name, phoneNumber: number_for(contact.phone),
             organization: contact.company, email: contact.email }.compact
    message_id(client.post('/send/contact', body, timeout: Whatsapp::Qr::Client::SEND_TIMEOUT))
  end
end
