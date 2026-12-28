# Masks personal data in free text (LGPD anonymization): e-mail, CPF/CNPJ,
# phone, CEP and street address by pattern, and the known values of the
# contact (name, e-mail, phone, identifier) wherever they appear.
#
#   masker = Lgpd::TextMasker.new(names: ['Maria Souza'], emails: ['m@x.com'], phones: ['+5511999990000'])
#   masker.mask('Sou a Maria, CPF 123.456.789-09') # => "Sou a [nome removido], CPF [documento removido]"
#
# Masking text that was already masked changes nothing, so a run cut short can
# simply start again. Over-masking (an order number that looks like a phone) is
# accepted: what matters is that no personal data stays.
class Lgpd::TextMasker
  LETTER = '\p{L}\p{N}'.freeze
  EMAIL = /[\p{L}\p{N}._%+'-]+@[\p{L}\p{N}.-]+\.[\p{L}]{2,}/i
  CNPJ = %r{(?<![\p{L}\p{N}])\d{2}\.?\d{3}\.?\d{3}/?\d{4}-?\d{2}(?![\p{L}\p{N}])}
  CPF = /(?<![\p{L}\p{N}])\d{3}\.?\d{3}\.?\d{3}-?\d{2}(?![\p{L}\p{N}])/
  CEP = /(?<![\p{L}\p{N}])\d{5}-\d{3}(?![\p{L}\p{N}])/
  # +55 (11) 99999-0000, 11 99999 0000, 999990000, (21) 3333-4444... Not inside
  # a word or code (wamid.HBgM..., order AB123456789).
  PHONE = /(?<![\p{L}\p{N}+])(?:\+\d{1,3}[\s.-]?)?(?:\(?\d{2,3}\)?[\s.-]?)?\d{4,5}[\s.-]?\d{4}(?![\p{L}\p{N}])/
  ADDRESS_WORDS = %w[rua avenida av travessa alameda rodovia estrada praça praca largo condomínio condominio residencial
                     apto apartamento street avenue road].freeze
  ADDRESS = /(?<![#{LETTER}])(?:#{ADDRESS_WORDS.join('|')})\.?\s+[^\n,;:()]{1,60}(?:,\s*(?:n[º°o.]?\s*)?\d+[A-Za-z]?)?/i
  NAME_STOPWORDS = %w[das dos del von van the].freeze
  MIN_NAME_PART = 3

  def initialize(names: [], emails: [], phones: [], identifiers: [], locale: I18n.locale)
    @locale = locale
    @known = build_known(names, emails, phones, identifiers)
  end

  def mask(value)
    case value
    when String then mask_string(value)
    when Hash then value.transform_values { |item| mask(item) }
    when Array then value.map { |item| mask(item) }
    else value
    end
  end

  def changed?(value)
    mask(value) != value
  end

  private

  # The tokens already in the text are kept as they are.
  def mask_string(text)
    return text if text.blank?

    text.split(tokens_pattern).each_with_index.map { |part, index| index.odd? ? part : mask_segment(part) }.join
  end

  def tokens_pattern
    @tokens_pattern ||= /(#{Regexp.union(%i[email document postal_code address phone name identifier].map { |kind| token(kind) }).source})/
  end

  def mask_segment(text)
    return text if text.empty?

    result = text.dup
    @known.each { |pattern, token| result = result.gsub(pattern, token) }
    result = result.gsub(EMAIL, token(:email))
    result = result.gsub(CNPJ, token(:document)).gsub(CPF, token(:document))
    result = result.gsub(CEP, token(:postal_code))
    result = result.gsub(ADDRESS, token(:address))
    result.gsub(PHONE, token(:phone))
  end

  def token(kind)
    I18n.t("lgpd.masks.#{kind}", locale: @locale)
  end

  # Longest first, so "Maria Souza" is masked before "Maria".
  def build_known(names, emails, phones, identifiers)
    patterns = emails.compact_blank.map { |email| [literal(email), token(:email)] }
    patterns += phones.compact_blank.filter_map { |phone| phone_pattern(phone) }.map { |pattern| [pattern, token(:phone)] }
    patterns += identifier_values(identifiers).map { |value| [literal(value), token(:identifier)] }
    patterns + name_values(names).map { |name| [literal(name), token(:name)] }
  end

  def identifier_values(identifiers)
    identifiers.compact_blank.map(&:to_s).select { |value| value.length >= 4 }.sort_by { |value| -value.length }
  end

  def name_values(names)
    full = names.compact_blank.map { |name| name.to_s.squish }.uniq
    parts = full.flat_map(&:split).map { |part| part.gsub(/[^#{LETTER}'-]/o, '') }
                .select { |part| part.length >= MIN_NAME_PART && NAME_STOPWORDS.exclude?(part.downcase) }
    (full + parts).uniq.sort_by { |value| -value.length }
  end

  def literal(value)
    /(?<![#{LETTER}])#{Regexp.escape(value.to_s)}(?![#{LETTER}])/i
  end

  # The last 8 digits, with any separator between them, with or without the
  # country and area code in front.
  def phone_pattern(phone)
    digits = phone.to_s.gsub(/\D/, '')
    return if digits.length < 8

    tail = digits[-8..].chars.join('[\s.()-]*')
    /(?<![#{LETTER}+])(?:\+?\d[\d\s.()-]{0,8})?#{tail}(?![#{LETTER}])/
  end
end
