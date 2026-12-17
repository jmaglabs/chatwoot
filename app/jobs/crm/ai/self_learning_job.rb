# Runs daily (config/schedule.yml). Queues one self-learning run per account
# that turned it on and has the CRM AI on with a budget (and the AI agents module on).
class Crm::Ai::SelfLearningJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    CrmAiSetting.where(self_learning_enabled: true, enabled: true).where.not(monthly_budget_cents: nil)
                .where(account_id: Account.feature_ai_agents.select(:id))
                .pluck(:account_id).each { |account_id| Crm::Ai::SelfLearningAccountJob.perform_later(account_id) }
  end
end
