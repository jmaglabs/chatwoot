class Crm::Leads::ConvertWonCardLeadsJob < ApplicationJob
  queue_as :low

  def perform(account, user)
    Crm::Leads::WonCardLeads.new(account).convert_all(user)
  end
end
