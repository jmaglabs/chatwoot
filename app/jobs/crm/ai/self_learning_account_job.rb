# Self-learning run of one account (see Crm::Ai::SelfLearning).
class Crm::Ai::SelfLearningAccountJob < ApplicationJob
  queue_as :low

  def perform(account_id)
    account = Account.find_by(id: account_id)
    Crm::Ai::SelfLearning.new(account).perform if account
  end
end
