# What a location or contact attachment says, for the channels that send it.
class SharedAttachments::Outgoing
  # nil when the message has neither.
  def self.for(message)
    attachment = message.attachments.first
    new(message, attachment) if attachment && (attachment.location? || attachment.contact?)
  end

  def initialize(message, attachment)
    @message = message
    @attachment = attachment
    @meta = attachment.meta || {}
  end

  delegate :location?, to: :@attachment

  def latitude
    @attachment.coordinates_lat
  end

  def longitude
    @attachment.coordinates_long
  end

  # Plain decimals, for the channels that take text: to_s would give "1.0e-05".
  def latitude_text
    format('%.7f', latitude)
  end

  def longitude_text
    format('%.7f', longitude)
  end

  def name
    @meta['name']
  end

  def address
    @meta['address']
  end

  # For the channels that require a title and an address: never empty, never invented.
  def title
    name || address || I18n.t('shared_attachments.location', locale: @message.account.locale.presence || I18n.default_locale)
  end

  def address_line
    (address if name) || "#{latitude_text}, #{longitude_text}"
  end

  def first_name
    @meta['firstName']
  end

  def last_name
    @meta['lastName']
  end

  def full_name
    [first_name, last_name].compact.join(' ')
  end

  def phone
    @attachment.fallback_title
  end

  # Digits of the WhatsApp account; nil when we do not know that the phone has one.
  def wa_id
    @meta['waId']
  end

  def email
    @meta['email']
  end

  def company
    @meta['company']
  end

  # waid is what makes WhatsApp show "Message" instead of "Invite".
  def vcard
    [
      'BEGIN:VCARD', 'VERSION:3.0', "N:#{escape(last_name)};#{escape(first_name)};;;", "FN:#{escape(full_name)}",
      ("ORG:#{escape(company)};" if company), "TEL;type=CELL;type=VOICE#{";waid=#{wa_id}" if wa_id}:#{phone}",
      ("EMAIL:#{escape(email)}" if email), 'END:VCARD'
    ].compact.join("\n")
  end

  private

  def escape(value)
    value.to_s.squish.gsub(/[\\,;]/) { |char| "\\#{char}" }
  end
end
