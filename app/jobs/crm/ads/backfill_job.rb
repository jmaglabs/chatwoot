# Builds the ads of every account from the messages received before the ads
# page existed. Safe to run again: a message is counted only once.
class Crm::Ads::BackfillJob < ApplicationJob
  queue_as :low

  def perform
    counted = CrmAdClick.where.not(message_id: nil).select(:message_id)
    messages = Message.incoming.with_ad_referral.where.not(id: counted).where(account_id: Account.feature_crm_ads.select(:id))
    messages.find_each do |message|
      Crm::Ads::Tracker.new(message).perform
    end
  end
end
