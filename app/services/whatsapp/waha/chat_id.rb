# Helpers for WhatsApp ids as WAHA sends them: "5511999999999@c.us", "123456789@lid",
# "5511999999999:12@s.whatsapp.net", "true_5511999999999@c.us_3EB0ABC".
module Whatsapp::Waha::ChatId
  PHONE_SUFFIXES = %w[@c.us @s.whatsapp.net].freeze
  GROUP_SUFFIX = '@g.us'.freeze
  IGNORED_SUFFIXES = [GROUP_SUFFIX, '@newsletter', '@broadcast'].freeze
  # Contact inbox source ids of WAHA inboxes: the phone digits, like every WhatsApp inbox, or the
  # lid while WhatsApp hides the phone of the contact.
  LID_SOURCE_ID_REGEX = /\A\d{1,25}@lid\z/
  # Groups keep their WAHA id as the source id: "120363000000000000@g.us" or the older "<phone>-<time>@g.us".
  GROUP_SOURCE_ID_REGEX = /\A\d{1,25}(?:-\d{1,15})?@g\.us\z/

  module_function

  def phone(id)
    value = id.to_s
    return unless PHONE_SUFFIXES.any? { |suffix| value.end_with?(suffix) }

    digits = value.split('@').first.split(':').first.gsub(/\D/, '')
    digits.presence
  end

  def lid?(id)
    id.to_s.end_with?('@lid')
  end

  def lid_source_id?(value)
    LID_SOURCE_ID_REGEX.match?(value.to_s)
  end

  def group_source_id?(value)
    GROUP_SOURCE_ID_REGEX.match?(value.to_s)
  end

  # WAHA chat id of a contact inbox source id: phone digits become "<digits>@c.us".
  def for_source_id(source_id)
    value = source_id.to_s.delete('+')
    value.match?(/\A\d+\z/) ? "#{value}@c.us" : value
  end

  # WhatsApp groups ("<id>@g.us") come in as group conversations of their own (Whatsapp::Waha::GroupResolver).
  def group?(id)
    value = id.to_s
    value.end_with?(GROUP_SUFFIX) && value.length > GROUP_SUFFIX.length
  end

  # Groups, channels, status updates and broadcast lists are not conversations with a contact.
  # WAHA brings groups in (group?); channels, status updates and broadcast lists stay out.
  def ignored?(id)
    value = id.to_s
    value.blank? || IGNORED_SUFFIXES.any? { |suffix| value.end_with?(suffix) }
  end

  # Phone digits of the account linked to the session (MeInfo from WAHA).
  def phone_from_me(me_info)
    return unless me_info.is_a?(Hash)

    phone(me_info['id']) || phone(me_info['jid'])
  end

  def same_phone?(digits, phone_number)
    expected = phone_number.to_s.gsub(/\D/, '')
    return false if digits.blank? || expected.blank?

    normalizer = Whatsapp::PhoneNumberNormalizationService.new(nil)
    normalizer.phone_number_candidates(digits.to_s).intersect?(normalizer.phone_number_candidates(expected))
  end

  # Message ids look like "true_<chat>_<short id>"; the short id is the part WhatsApp shares
  # across the different serialised forms.
  def short_id(message_id)
    message_id.to_s.split('_').last.presence
  end

  # Last message of the scope whose source id ends with "_<short id>" of the given id.
  def last_by_short_id(scope, message_id)
    short = short_id(message_id)
    return if short.blank?

    scope.where('source_id LIKE ?', "%#{ActiveRecord::Base.sanitize_sql_like("_#{short}")}").last
  end
end
