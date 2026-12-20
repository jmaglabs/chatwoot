# Daily audit of one account and one day (see Crm::Ai::DailyAudit), shown as
# one row in Uso da IA > Em segundo plano with its AI calls.
class Crm::Ai::DailyAuditAccountJob < ApplicationJob
  queue_as :low

  def perform(account_id, date)
    account = Account.find_by(id: account_id)
    return unless account && AccountModules.enabled?(account, 'ai_agents')

    CrmAiBackgroundRun.track(account: account, kind: Crm::Ai::DailyAudit::FEATURE) do |run|
      Crm::Ai::DailyAudit.new(account, date: Date.iso8601(date)).perform(run: run)
    end
  end
end
