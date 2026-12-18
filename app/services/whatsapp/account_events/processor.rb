# Handles one change of a WhatsApp webhook that is about the WhatsApp account, a number, a
# template or a Flow, not about a customer message. It never creates a contact, a conversation or a customer
# message. Field reference:
# https://developers.facebook.com/documentation/business-messaging/whatsapp/webhooks/overview
class Whatsapp::AccountEvents::Processor
  HANDLERS = {
    'message_template_status_update' => 'Whatsapp::AccountEvents::TemplateStatus',
    'message_template_quality_update' => 'Whatsapp::AccountEvents::TemplateQuality',
    'template_category_update' => 'Whatsapp::AccountEvents::TemplateCategory',
    'account_update' => 'Whatsapp::AccountEvents::AccountUpdate',
    'account_alerts' => 'Whatsapp::AccountEvents::AccountAlert',
    'phone_number_quality_update' => 'Whatsapp::AccountEvents::SendingLimit',
    'business_capability_update' => 'Whatsapp::AccountEvents::SendingLimit',
    'flows' => 'Whatsapp::AccountEvents::FlowStatus'
  }.freeze
  FIELDS = HANDLERS.keys.freeze

  # The WhatsApp account a change is about. account_update can arrive through another business
  # (partner events); waba_info then names the affected account.
  def self.business_account_id(entry, change)
    value = change[:value].is_a?(Hash) ? change[:value] : {}
    named = value.dig(:waba_info, :waba_id) if change[:field] == 'account_update' && value[:waba_info].is_a?(Hash)
    (named.presence || entry[:id]).to_s
  end

  def initialize(channel:, payload:)
    @channel = channel
    @entry = payload.with_indifferent_access.dig(:entry, 0)
    @change = @entry.dig(:changes, 0)
  end

  def perform
    handler = HANDLERS[@change[:field]]
    value = @change[:value]
    return if handler.nil? || !value.is_a?(Hash)

    handler.constantize.new(channel: @channel, value: value, notifier: notifier).perform
  end

  private

  def notifier
    Whatsapp::AccountEvents::Notifier.new(
      channel: @channel, occurred_at: occurred_at, business_account_id: self.class.business_account_id(@entry, @change)
    )
  end

  # entry.time is when Meta raised the event; a retry keeps it.
  def occurred_at
    seconds = @entry[:time].to_i
    seconds.positive? ? [Time.zone.at(seconds), Time.current].min : Time.current
  end
end
