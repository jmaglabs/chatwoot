# Runs daily (config/schedule.yml). Queues one self-learning run per account
# that turned it on and has the CRM AI on (and the AI agents module on). The
# monthly limit is optional: an account without one still learns; without its
# own key the run makes no call.
class Crm::Ai::SelfLearningJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    CrmAiSetting.where(self_learning_enabled: true, enabled: true)
                .where(account_id: Account.feature_ai_agents.select(:id))
                .pluck(:account_id).each { |account_id| Crm::Ai::SelfLearningAccountJob.perform_later(account_id) }
  end
end
