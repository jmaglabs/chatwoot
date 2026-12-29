# Texts of a "Solicitação de pagamento" built from content_attributes.payment_request:
# - #content: markdown message for every channel (and the fallback outside the
#   WhatsApp Cloud API), with the payment data written out;
# - #body: the short text of the WhatsApp interactive order_details message.
class PaymentRequests::TextFormatter
  MARKDOWN_SPECIAL = /([\\`*_~<\[\]])/
  # Next to these, or at the edges of the text, the marks of a bold text always
  # open and close. In other places they could reach the customer as asterisks.
  BEFORE_BOLD = /[\s\u00A0[[:punct:]&&\p{ASCII}]]\z/
  AFTER_BOLD = /\A[\s\u00A0[[:punct:]&&\p{ASCII}]]/
  BODY_LIMIT = 1024

  # The codes and links of the payment request of a message: they are not
  # markdown and must reach the customer exactly as typed.
  def self.verbatim(content_attributes)
    request = (content_attributes || {}).with_indifferent_access[:payment_request]
    return [] unless request.is_a?(Hash)

    request.values_at(:pix_code, :boleto_line, :payment_link).map { |value| value.to_s.strip }.compact_blank
  end

  def initialize(attributes)
    @attributes = (attributes || {}).with_indifferent_access
  end

  def self.money(cents)
    ActiveSupport::NumberHelper.number_to_currency(
      BigDecimal(cents.to_i) / 100, unit: 'R$ ', separator: ',', delimiter: '.', precision: 2, format: '%u%n'
    )
  end

  def self.date(iso_date)
    Date.iso8601(iso_date.to_s).strftime('%d/%m/%Y')
  rescue Date::Error
    nil
  end

  def content
    [
      "**#{t('title')}**",
      "#{t('amount')}: **#{self.class.money(@attributes[:amount_cents])}**",
      due_line,
      sentence(escape(@attributes[:description]), '**') { |text| escape(text).gsub(/\s*[\r\n]\s*/, "\n\n") },
      method_block(:pix_code, 'pix'),
      method_block(:boleto_line, 'boleto'),
      method_block(:payment_link, 'link')
    ].compact.join("\n\n")
  end

  # Only the description gets shorter to fit, in every place where the text
  # repeats it: the rest of the text and the due date always go out.
  def body
    due = due_line
    room = BODY_LIMIT - (due ? due.length + 2 : 0)
    [sentence(fitted_description(room), '*'), due].compact.join("\n\n")
  end

  private

  # The text of the account (PaymentRequests::Settings), or the default one, with
  # the description in bold where the marks are safe. The block prepares only the
  # text around the description.
  def sentence(description, mark, &prepare)
    parts = template_parts
    parts = parts.map(&prepare) if prepare
    last = parts.size - 1
    parts.each_with_index.reduce(+'') do |text, (part, index)|
      next text << part if index == last

      bold = bold_edge?(part, BEFORE_BOLD, index.zero?) &&
             bold_edge?(parts[index + 1], AFTER_BOLD, index + 1 == last)
      text << part << (bold ? "#{mark}#{description}#{mark}" : description)
    end
  end

  def bold_edge?(part, pattern, outer)
    part.empty? ? outer : part.match?(pattern)
  end

  def fitted_description(room)
    description = @attributes[:description].to_s
    parts = template_parts
    times = parts.size - 1
    return description if times.zero?

    # 2 for the marks of the bold text.
    description.truncate([((room - parts.sum(&:length)) / times) - 2, 1].max, omission: '…')
  end

  def template_parts
    token = PaymentRequests::Settings::DESCRIPTION_TOKEN
    (@attributes[:message_template].presence || t('sentence', description: token)).split(token, -1)
  end

  def due_line
    date = self.class.date(@attributes[:due_date])
    "#{t('due_date')}: #{date}" if date
  end

  def method_block(field, label)
    value = @attributes[field].to_s.strip
    return if value.blank?

    name = @attributes.dig(:labels, label)
    "**#{name.present? ? escape(name) : t(label)}:**\n\n#{value}"
  end

  def escape(text)
    text.to_s.gsub(MARKDOWN_SPECIAL) { "\\#{Regexp.last_match(1)}" }
  end

  def t(key, **)
    I18n.t("payment_requests.message.#{key}", locale: :pt_BR, **)
  end
end
