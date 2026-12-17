# Texts of a "Solicitação de pagamento" built from content_attributes.payment_request:
# - #content: markdown message for every channel (and the fallback outside the
#   WhatsApp Cloud API), with the payment data written out;
# - #body: the short text of the WhatsApp interactive order_details message.
class PaymentRequests::TextFormatter
  MARKDOWN_SPECIAL = /([\\`*_~\[\]])/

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
      t('sentence', description: "**#{escape(@attributes[:description])}**"),
      method_block(:pix_code, 'pix'),
      method_block(:boleto_line, 'boleto'),
      method_block(:payment_link, 'link')
    ].compact.join("\n\n")
  end

  def body
    [
      t('sentence', description: "*#{@attributes[:description]}*"),
      due_line
    ].compact.join("\n\n")
  end

  private

  def due_line
    date = self.class.date(@attributes[:due_date])
    "#{t('due_date')}: #{date}" if date
  end

  def method_block(field, label)
    value = @attributes[field].to_s.strip
    return if value.blank?

    "**#{t(label)}:**\n\n#{value}"
  end

  def escape(text)
    text.to_s.gsub(MARKDOWN_SPECIAL) { "\\#{Regexp.last_match(1)}" }
  end

  def t(key, **)
    I18n.t("payment_requests.message.#{key}", locale: :pt_BR, **)
  end
end
