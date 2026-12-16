# Picks the category of a customer reply by keywords. Case and accents are
# ignored and keywords match whole words (or whole phrases). The longest
# matching keyword wins, so "nao quero" beats "quero"; on a tie the first
# category wins. nil means no category matched (the run takes "other").
class Crm::Followups::KeywordClassifier
  def self.classify(text, categories)
    normalized = normalize(text)
    return nil if normalized.blank?

    best_key = nil
    best_length = 0
    Array(categories).each do |category|
      next unless category.is_a?(Hash)

      length = longest_match(normalized, category['keywords'])
      if length > best_length
        best_key = category['key']
        best_length = length
      end
    end
    best_key
  end

  # Length of the longest keyword found in the text (0 when none).
  def self.longest_match(text, keywords)
    Array(keywords).map { |keyword| normalize(keyword) }.compact_blank
                   .select { |keyword| match?(text, keyword) }.map(&:length).max.to_i
  end

  def self.normalize(text)
    ActiveSupport::Inflector.transliterate(text.to_s.unicode_normalize(:nfc), '').downcase.gsub(/\s+/, ' ').strip
  end

  def self.match?(text, keyword)
    text.match?(/(?<![[:alnum:]])#{Regexp.escape(keyword)}(?![[:alnum:]])/)
  end
end
