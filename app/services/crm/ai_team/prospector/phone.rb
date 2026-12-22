# Brazilian phones of Google Maps ("(21) 96677-7032") in the form the contacts
# keep (+5521966777032), and the forms the same number may already have in the
# account (with and without the ninth digit of mobiles).
module Crm::AiTeam::Prospector::Phone
  module_function

  # nil for what is not a Brazilian number with area code (0800, short numbers).
  def e164(raw)
    raw = raw.to_s.strip
    return if raw.blank? || raw.gsub(/\D/, '').start_with?('0800', '0300', '0500', '0900')

    digits = raw.gsub(/\D/, '').sub(/\A0+/, '')
    digits = "55#{digits}" if [10, 11].include?(digits.length)
    return unless digits.start_with?('55') && [12, 13].include?(digits.length)

    "+#{digits}"
  end

  def variants(phone)
    digits = phone.to_s.delete('+')
    list = [phone]
    if digits.length == 13 && digits[4] == '9'
      list << "+#{digits[0, 4]}#{digits[5..]}"
    elsif digits.length == 12 && digits[4].to_i >= 6
      list << "+#{digits[0, 4]}9#{digits[4..]}"
    end
    list
  end

  def existing?(account, phone)
    Contact.exists?(account_id: account.id, phone_number: variants(phone))
  end

  # The person or company asked not to be contacted (Lista de bloqueio).
  def blacklisted?(account, phone)
    variants(phone).any? do |number|
      ContactBlacklistIdentity.exists?(account_id: account.id, digest: ContactBlacklist::Fingerprints.phone(account.id, number))
    end
  end
end
