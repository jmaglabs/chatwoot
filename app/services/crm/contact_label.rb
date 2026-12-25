# How a contact shows on the screens when its name is a raw WhatsApp id
# ("5521999999999@c.us", "...@s.whatsapp.net", "...@lid") or only digits: its
# internal or WhatsApp name, else its phone formatted ("(21) 99999-9999" for
# Brazil, "+1 415-555-0100" for the others), else nil. A real name stays.
#
#   Crm::ContactLabel.for(contact) # => "(21) 99999-9999"
module Crm::ContactLabel
  RAW_ID = /\A\+?[\d\s().-]*\d[\d\s().-]*(@(c\.us|s\.whatsapp\.net|lid))?\z|@(c\.us|s\.whatsapp\.net|lid)\z/i

  module_function

  def for(contact)
    return if contact.nil?

    name = contact.name.to_s.strip
    return name if name.present? && !raw?(name)

    readable_name(contact) || phone(contact.phone_number.presence || (name unless lid?(name)))
  end

  def raw?(text)
    RAW_ID.match?(text.to_s.strip)
  end

  def readable_name(contact)
    [contact.try(:internal_name), contact.try(:whatsapp_name)].map { |value| value.to_s.strip }.find { |value| value.present? && !raw?(value) }
  end

  # The phone of a WhatsApp id or number, formatted; nil when it is not a phone.
  def phone(value)
    digits = value.to_s.sub(/@.*\z/, '').gsub(/\D/, '')
    return if digits.length < 8

    parsed = TelephoneNumber.parse("+#{digits}")
    return digits unless parsed.valid?

    parsed.country&.country_id == 'BR' ? parsed.national_number : parsed.international_number
  end

  def lid?(text)
    text.to_s.downcase.end_with?('@lid')
  end
end
