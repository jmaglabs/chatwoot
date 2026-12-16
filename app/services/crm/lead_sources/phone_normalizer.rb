# Turns the phone typed in a form into E.164 ("+5511987654321") when it is a
# valid number. Numbers without "+" are read first as national numbers of the
# account country (from its locale, e.g. pt_BR -> BR; BR when the locale has
# no region), then as international numbers without the "+".
class Crm::LeadSources::PhoneNormalizer
  FALLBACK_COUNTRY = 'BR'.freeze

  def self.call(raw, account:)
    new(raw, account).perform
  end

  def initialize(raw, account)
    @raw = raw.to_s.strip
    @account = account
  end

  def perform
    digits = @raw.gsub(/\D/, '')
    return if digits.length < 8 || digits.length > 15

    candidates = if @raw.start_with?('+', '00')
                   [parse("+#{digits.delete_prefix('00')}", nil)]
                 else
                   [parse(digits, country), parse("+#{digits}", nil)]
                 end
    candidates.compact.first
  end

  private

  def parse(number, country)
    parsed = country ? TelephoneNumber.parse(number, country) : TelephoneNumber.parse(number)
    return unless parsed.valid?

    e164 = parsed.e164_number
    e164 = "+#{e164}" unless e164.start_with?('+')
    e164.match?(/\A\+[1-9]\d{1,14}\z/) ? e164 : nil
  end

  def country
    region = @account&.locale.to_s.split(/[_-]/)[1]
    (region.presence || FALLBACK_COUNTRY).downcase.to_sym
  end
end
