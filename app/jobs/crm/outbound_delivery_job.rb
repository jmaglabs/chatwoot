# Delivers one queued automated bubble (see Crm::Outbound::Delivery). Safe to
# run more than once for the same row. A case answer also tells its case whether
# it reached the customer (Crm::SupportCases).
class Crm::OutboundDeliveryJob < ApplicationJob
  # The rows are often queued inside a longer transaction.
  self.enqueue_after_transaction_commit = true

  queue_as :medium

  def perform(outbound_id)
    row = Crm::Outbound::Delivery.new(outbound_id).perform
    Crm::SupportCases.sync_outbound(row)
  end
end
