# Somebody who already talks to the page came back by an ad or a link. There is no message yet.
class Webhooks::FacebookReferralJob < ApplicationJob
  queue_as :default

  def perform(event)
    response = Integrations::Facebook::MessageParser.new(event)
    Channel::FacebookPage.where(page_id: response.recipient_id).find_each do |page|
      Facebook::AdClick.new(inbox: page.inbox, person_id: response.sender_id).keep(response.referral)
    end
  end
end
