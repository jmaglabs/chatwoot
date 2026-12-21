# sendLocation and sendContact of the Evolution API.
module Whatsapp::Qr::Evolution::LocationAndContact
  # Name and address are required by Evolution, but may be empty.
  def send_location(chat, location)
    body = { number: number_for(chat), latitude: location.latitude, longitude: location.longitude, name: location.name.to_s,
             address: location.address.to_s }
    message_id(client.post("/message/sendLocation/#{escape(instance)}", body, timeout: Whatsapp::Qr::Client::SEND_TIMEOUT))
  end

  def send_contact(chat, contact)
    card = { fullName: contact.full_name, wuid: contact.wa_id, phoneNumber: contact.phone, organization: contact.company,
             email: contact.email }.compact
    body = { number: number_for(chat), contact: [card] }
    message_id(client.post("/message/sendContact/#{escape(instance)}", body, timeout: Whatsapp::Qr::Client::SEND_TIMEOUT))
  end
end
