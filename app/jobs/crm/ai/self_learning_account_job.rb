# Self-learning run of one account (see Crm::Ai::SelfLearning), followed by
# the review of conversations its AI agents could not solve (see
# Crm::Ai::InstructionCoach). Both only create suggestions for an administrator.
class Crm::Ai::SelfLearningAccountJob < ApplicationJob
  queue_as :low

  def perform(account_id)
    account = Account.find_by(id: account_id)
    return unless account && AccountModules.enabled?(account, 'ai_agents')

    Crm::Ai::SelfLearning.new(account).perform
    Crm::Ai::InstructionCoach.new(account).perform
  end
end
