# The addresses of a person as keyed hashes, so that the blacklist recognizes
# them without keeping the phone or the email after the contact is deleted.
module ContactBlacklist::Fingerprints
  PHONE_CHANNELS = %w[Channel::Whatsapp Channel::TwilioSms Channel::Sms].freeze
  PHONE_FORMAT = /\A\+?\d{8,15}\z/
  # Only countries whose two ways of writing a mobile always belong to the same person.
  PHONE_NORMALIZERS = [Whatsapp::PhoneNormalizers::BrazilPhoneNormalizer, Whatsapp::PhoneNormalizers::MexicoPhoneNormalizer].freeze

  class << self
    def for_contact(contact)
      account_id = contact.account_id
      [
        phone(account_id, contact.phone_number), email(account_id, contact.email),
        digest(account_id, :identifier, contact.identifier), *channels(contact)
      ].compact.uniq
    end

    def phone(account_id, number)
      digits = number.to_s.gsub(/\D/, '')
      normalizer = PHONE_NORMALIZERS.map(&:new).find { |candidate| candidate.handles_country?(digits) }
      digest(account_id, :phone, normalizer ? normalizer.normalize(digits) : digits)
    end

    def email(account_id, address)
      digest(account_id, :email, address.to_s.strip.downcase)
    end

    private

    def channels(contact)
      ids = ContactInbox.where(contact_id: contact.id).joins(:inbox).pluck(:inbox_id, :source_id, 'inboxes.channel_type')
      ids.flat_map do |inbox_id, source_id, channel_type|
        [digest(contact.account_id, "inbox-#{inbox_id}", source_id), channel_phone(contact.account_id, channel_type, source_id)]
      end
    end

    def channel_phone(account_id, channel_type, source_id)
      number = source_id.delete_prefix('whatsapp:')
      phone(account_id, number) if PHONE_CHANNELS.include?(channel_type) && number.match?(PHONE_FORMAT)
    end

    def digest(account_id, kind, value)
      return if value.blank?

      OpenSSL::HMAC.hexdigest('SHA256', key, "#{account_id}:#{kind}:#{value}")
    end

    def key
      @key ||= Rails.application.key_generator.generate_key('contact_blacklist', 32)
    end
  end
end
