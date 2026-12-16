# Tells whether a customer message is an exit keyword (SAIR, PARAR, STOP...).
#
# The WHOLE message must be the keyword: case, accents, punctuation, symbols
# (emoji included) and extra spaces are ignored, but a keyword inside a longer
# sentence does not count ("Não vou parar de comprar" is not an opt-out).
#
#   Crm::SendStop::KeywordMatcher.match('  Pará!! ', %w[SAIR PARAR]) # => "PARAR"
#   Crm::SendStop::KeywordMatcher.match('quero parar', %w[PARAR])     # => nil
module Crm::SendStop::KeywordMatcher
  # Longer texts are never just a keyword; skip normalizing them.
  MAX_TEXT_LENGTH = 200

  module_function

  # Returns the configured keyword that matched (as configured) or nil.
  def match(text, keywords)
    return if text.blank? || text.length > MAX_TEXT_LENGTH

    normalized = normalize(text)
    return if normalized.empty?

    Array(keywords).find { |keyword| normalize(keyword) == normalized }
  end

  # Lowercase, without accents, punctuation or symbols, single spaces.
  def normalize(text)
    text.to_s
        .unicode_normalize(:nfkd)
        .gsub(/\p{Mn}/, '')
        .downcase
        .gsub(/[\p{P}\p{S}\p{Cc}\p{Cf}]/, ' ')
        .squish
  end
end
