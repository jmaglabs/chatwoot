# Event names Meta accepts for business_messaging (WhatsApp, Messenger,
# Instagram), from the Conversions API for Business Messaging FAQ, read on
# 17/12/2026. Other names (e.g. the pixel's "Lead" or "Contact") are refused
# with HTTP 400, so the dashboard offers only these.
module MetaCapi::Events
  NAMES = %w[
    LeadSubmitted QualifiedLead Purchase
    ViewContent AddToCart InitiateCheckout CartAbandoned
    OrderCreated OrderShipped OrderDelivered OrderCanceled OrderReturned
    RatingProvided ReviewProvided
  ].freeze

  module_function

  def valid?(name)
    NAMES.include?(name.to_s)
  end
end
