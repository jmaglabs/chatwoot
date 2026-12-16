# Brings the webhook of an existing WAHA session up to date (new events or a new Chatwoot URL).
# WAHA restarts the session to apply it, so this runs in the background, away from the screen poll.
class Whatsapp::Waha::WebhookSyncJob < ApplicationJob
  queue_as :low

  def perform(channel_id)
    channel = Channel::Whatsapp.find_by(id: channel_id, provider: 'waha')
    return if channel.blank? || channel.inbox.blank?

    channel.waha_session_service.sync_webhook!
  rescue Whatsapp::Waha::Client::Error => e
    Rails.logger.warn "[WAHA] Webhook of channel #{channel_id} not updated: #{e.message.to_s.truncate(200)}"
  end
end
