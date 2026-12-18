# Template, account and marketing-choice events come together with the message fields. When Meta refuses
# the whole list, only the message fields are subscribed, so nothing that already works is lost.
module Whatsapp::OptionalWebhookFields
  OPTIONAL_FIELDS = Webhooks::WhatsappAccountEventsJob::FIELDS

  private

  def subscribe_app_with_fallback(waba_id, fields)
    subscribe_app_to_waba(waba_id, subscribed_fields: fields)
  rescue StandardError => e
    required = fields - OPTIONAL_FIELDS
    raise if required == fields

    Rails.logger.warn("[WHATSAPP] Meta refused the full webhook field list, subscribing only #{required.join(', ')}: #{e.message}")
    subscribe_app_to_waba(waba_id, subscribed_fields: required)
  end
end
