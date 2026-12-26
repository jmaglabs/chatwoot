# Daily round of one account and one day (see Crm::Ai::DailyRound: it rates and
# learns), shown as one row in Uso da IA > Em segundo plano with its AI calls.
# It reads in batches (Crm::Ai::DailyReadingJob) until the day is read.
class Crm::Ai::DailyAuditAccountJob < ApplicationJob
  queue_as :low

  def perform(account_id, date)
    account = Account.find_by(id: account_id)
    return unless account && AccountModules.enabled?(account, 'ai_agents')

    Crm::Ai::DailyReadingJob.start!(account, Crm::Ai::DailyAudit::FEATURE, date: Date.iso8601(date))
  end
end
