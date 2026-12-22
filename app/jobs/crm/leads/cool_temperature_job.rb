# Every hour: hot and warm leads with no news for a while cool down one step,
# as each account set it in "Temperatura automática" (Crm::Leads::Temperature).
class Crm::Leads::CoolTemperatureJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    Account.where(id: account_ids).find_each do |account|
      Crm::Leads::Temperature.cool_account(account)
    end
  end

  private

  # Only accounts with a lead that could be due with the shortest setting.
  def account_ids
    shortest = Crm::Leads::Temperature::HOT_DAYS_RANGE.min.days.ago
    CrmLeadMark.active.open_leads.where(temperature: Crm::Leads::Temperature::COOLS_TO.keys)
               .where("#{Crm::Leads::Temperature::CLOCK_SQL} <= ?", shortest).distinct.pluck(:account_id)
  end
end
