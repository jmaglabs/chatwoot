# The reaction of a customer to a message on Messenger.
class Webhooks::FacebookReactionJob < ApplicationJob
  queue_as :default

  def perform(event)
    messaging = JSON.parse(event)['messaging'].with_indifferent_access

    Channel::FacebookPage.where(page_id: messaging.dig(:recipient, :id)).find_each do |channel|
      MessageReactions::MetaWebhookService.new(channel: channel, messaging: messaging).perform if channel.inbox
    end
  end
end
