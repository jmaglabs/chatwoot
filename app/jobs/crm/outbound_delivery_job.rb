# Delivers one queued automated bubble (see Crm::Outbound::Delivery). Safe to
# run more than once for the same row.
class Crm::OutboundDeliveryJob < ApplicationJob
  queue_as :medium

  def perform(outbound_id)
    Crm::Outbound::Delivery.new(outbound_id).perform
  end
end
