class Crm::Leads::MarkExistingContactsJob < ApplicationJob
  queue_as :low

  def perform(rule)
    Crm::Leads::ExistingContacts.new(rule).mark_all
  end
end
