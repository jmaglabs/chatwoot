# Builds the Meta interactive "order_details" (review_and_pay, Brazil) payload of
# a message created by PaymentRequests::SendService. Every payment method the
# agent filled in becomes one payment_settings entry: pix_dynamic_code, boleto
# and payment_link.
# Docs: developers.facebook.com/documentation/business-messaging/whatsapp/payments/payments-br/
class Whatsapp::PaymentRequests::OrderDetailsPayload
  OFFSET = 100
  ITEM_NAME_MAX = 60
  EXPIRATION_MIN_SECONDS = 300

  def initialize(message)
    @message = message
  end

  def applicable?
    attributes.present? && attributes['via'] == 'interactive' && attributes['amount_cents'].to_i.positive? &&
      payment_settings.any?
  end

  def payload
    {
      type: 'order_details',
      body: { text: PaymentRequests::TextFormatter.new(attributes).body.truncate(1024) },
      action: { name: 'review_and_pay', parameters: parameters }
    }
  end

  private

  def parameters
    {
      reference_id: attributes['reference_id'],
      type: 'digital-goods',
      payment_type: 'br',
      payment_settings: payment_settings,
      currency: 'BRL',
      total_amount: money(amount),
      order: order
    }
  end

  def order
    {
      status: 'pending',
      items: [{ retailer_id: 'cobranca', name: attributes['description'].to_s.truncate(ITEM_NAME_MAX),
                amount: money(amount), quantity: 1 }],
      subtotal: money(amount),
      tax: money(0),
      expiration: expiration
    }.compact
  end

  def payment_settings
    @payment_settings ||= [pix_setting, boleto_setting, link_setting].compact
  end

  def pix_setting
    return if attributes['pix_code'].blank? || attributes['pix_key'].blank? || attributes['pix_key_type'].blank?

    { type: 'pix_dynamic_code',
      pix_dynamic_code: { code: attributes['pix_code'], merchant_name: attributes['pix_merchant_name'].to_s,
                          key: attributes['pix_key'], key_type: attributes['pix_key_type'] } }
  end

  def boleto_setting
    return if attributes['boleto_line'].blank?

    { type: 'boleto', boleto: { digitable_line: attributes['boleto_line'] } }
  end

  def link_setting
    return if attributes['payment_link'].blank?

    { type: 'payment_link', payment_link: { uri: attributes['payment_link'] } }
  end

  # The due date ends at 23:59:59 in Brasília. Meta needs at least 5 minutes ahead.
  def expiration
    return if attributes['due_date'].blank?

    ends_at = Date.iso8601(attributes['due_date']).in_time_zone(PaymentRequests::SendService::TIME_ZONE).end_of_day
    return if ends_at < EXPIRATION_MIN_SECONDS.seconds.from_now

    { timestamp: ends_at.to_i.to_s,
      description: I18n.t('payment_requests.message.expiration', date: ends_at.strftime('%d/%m/%Y'), locale: :pt_BR) }
  rescue Date::Error
    nil
  end

  def money(value)
    { value: value.to_i, offset: OFFSET }
  end

  def amount
    attributes['amount_cents'].to_i
  end

  def attributes
    @attributes ||= (@message.content_attributes || {}).with_indifferent_access[:payment_request]
  end
end
