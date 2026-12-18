# Tells the customer what the team answered in a case. Safe to run twice for
# the same step (see Crm::SupportCases::CustomerMessage).
class Crm::SupportCases::ReplyJob < ApplicationJob
  queue_as :default

  def perform(event_id)
    event = SupportCaseEvent.find_by(id: event_id)
    Crm::SupportCases::CustomerMessage.new(event).perform if event
  end
end
