# Adds the click of an incoming message that came from an ad (Crm::Ads::Tracker).
class Crm::Ads::TrackJob < ApplicationJob
  queue_as :low

  def perform(message)
    Crm::Ads::Tracker.new(message).perform
  end
end
