# Reads from Meta's message status webhook that the answer went out inside a Free Entry Point.
# The proof is the price type (`pricing.type`), or the older names `pricing.category` and `conversation.origin.type`.
# Docs: https://developers.facebook.com/documentation/business-messaging/whatsapp/webhooks/reference/messages/status
class Whatsapp::ServiceWindow::StatusWebhook
  FREE_ENTRY_POINT_PRICE = 'free_entry_point'.freeze
  FREE_ENTRY_POINT_ORIGIN = 'referral_conversion'.freeze

  def initialize(conversation, status)
    @conversation = conversation
    @status = status
  end

  def perform
    return unless free_entry_point?

    Whatsapp::ServiceWindow::Recorder.new(@conversation).free_entry_point(
      occurred_at: epoch(@status[:timestamp]),
      expires_at: epoch(@status.dig(:conversation, :expiration_timestamp)),
      meta_id: @status.dig(:conversation, :id)
    )
  end

  private

  def free_entry_point?
    @status.dig(:pricing, :type) == FREE_ENTRY_POINT_PRICE ||
      [@status.dig(:pricing, :category), @status.dig(:conversation, :origin, :type)].include?(FREE_ENTRY_POINT_ORIGIN)
  end

  def epoch(value)
    Time.zone.at(value.to_i) if value.present?
  end
end
