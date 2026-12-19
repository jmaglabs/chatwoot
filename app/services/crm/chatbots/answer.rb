# Reads the customer's answer to a question. Returns the value to save, or nil
# when the answer is not what was asked.
module Crm::Chatbots::Answer
  TYPES = %w[text number email phone cpf date].freeze
  TEXT_MAX = 1000
  EMAIL = /[\w.+-]+@[\w-]+(?:\.[\w-]+)+/

  class << self
    # The last message counts first; a free text keeps everything that was written.
    def read(type, texts, account:)
      texts = texts.map { |text| text.to_s.strip }.compact_blank
      return texts.join("\n").first(TEXT_MAX).presence if type == 'text'

      texts.reverse_each do |text|
        value = type == 'phone' ? phone(text, account) : send(type, text)
        return value unless value.nil?
      end
      nil
    end

    private

    # "1.234,56", "1,234.56", "R$ 50", "10 anos"
    def number(text)
      digits = text[/-?\d[\d.,]*/]&.sub(/[.,]+\z/, '')
      return if digits.nil? || text.scan(/\d[\d.,]*/).size > 1

      value = BigDecimal(decimal(digits), exception: false)
      return if value.nil? || value.abs >= 10**15

      value.frac.zero? ? value.to_i : value.to_f
    end

    # The last separator is the decimal one, unless it splits thousands.
    def decimal(digits)
      separator = digits[/[.,](?=\d*\z)/]
      return digits if separator.nil?

      thousands = digits.match?(/\A-?\d{1,3}(?:#{Regexp.escape(separator)}\d{3})+\z/)
      return digits.delete(separator) if thousands

      whole, _, cents = digits.rpartition(separator)
      "#{whole.delete('.,')}.#{cents}"
    end

    def email(text)
      found = text[EMAIL]&.downcase
      found if found&.match?(Devise.email_regexp)
    end

    def phone(text, account)
      Crm::LeadSources::PhoneNormalizer.call(text, account: account)
    end

    def cpf(text)
      digits = text.gsub(/\D/, '')
      return unless digits.length == 11 && digits.squeeze.length > 1
      return unless cpf_digit(digits, 9) == digits[9].to_i && cpf_digit(digits, 10) == digits[10].to_i

      digits.sub(/(\d{3})(\d{3})(\d{3})(\d{2})/, '\1.\2.\3-\4')
    end

    def cpf_digit(digits, size)
      sum = digits.first(size).chars.each_with_index.sum { |digit, index| digit.to_i * (size + 1 - index) }
      (sum * 10 % 11) % 10
    end

    # "25/12/2026", "25-12-26", "2026-12-25" or "25/12" (this year).
    def date(text)
      year, month, day = date_parts(text)
      return if year.nil?

      Date.new(year, month, day).iso8601
    rescue Date::Error
      nil
    end

    def date_parts(text)
      if (iso = text.match(/\b(\d{4})-(\d{1,2})-(\d{1,2})\b/))
        iso.captures.map(&:to_i)
      elsif (local = text.match(%r{(?<!\d)(\d{1,2})[/.-](\d{1,2})(?:[/.-](\d{4}|\d{2}))?(?!\d)}))
        day, month, year = local.captures.map { |part| part&.to_i }
        [full_year(year), month, day]
      end
    end

    # "85" is 1985, "26" is 2026.
    def full_year(year)
      today = Time.zone.today
      return today.year if year.nil?
      return year if year > 99

      year + 2000 > today.year + 10 ? year + 1900 : year + 2000
    end
  end
end
