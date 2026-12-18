# WhatsApp Cloud webhooks that are not messages: the customer's marketing choice, templates and the
# WhatsApp account. Kept apart from Webhooks::WhatsappEventsJob, so they never reach the code that
# creates contacts, conversations and messages. Runs once per inbox (the router already found it).
class Webhooks::WhatsappAccountEventsJob < ApplicationJob
  MARKETING_FIELD = 'user_preferences'.freeze
  FIELDS = [MARKETING_FIELD, *Whatsapp::AccountEvents::Processor::FIELDS].freeze

  queue_as :low

  def perform(channel_id, payload)
    channel = Channel::Whatsapp.find_by(id: channel_id, provider: 'whatsapp_cloud')
    return if channel&.inbox.nil? || !channel.account.active?

    payload = payload.with_indifferent_access
    change = payload.dig(:entry, 0, :changes, 0)
    return Whatsapp::AccountEvents::Processor.new(channel: channel, payload: payload).perform unless change[:field] == MARKETING_FIELD

    Whatsapp::MarketingPreferencesService.new(channel: channel, value: change[:value]).perform if change[:value].is_a?(Hash)
  end
end
