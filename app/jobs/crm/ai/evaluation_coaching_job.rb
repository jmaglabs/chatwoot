# Writes the suggestions of one person from their ratings (Crm::Ai::EvaluationCoaching).
class Crm::Ai::EvaluationCoachingJob < ApplicationJob
  queue_as :low

  def perform(account_id, user_id)
    account = Account.find_by(id: account_id)
    user = account&.users&.find_by(id: user_id)
    return if user.nil?

    Crm::Ai::EvaluationCoaching.new(account, user).write!
  rescue StandardError => e
    # Not raised: another try could pay for the same writing again. It is asked again later.
    CrmAiEvaluationCoaching.where(account_id: account_id, user_id: user_id).find_each { |row| row.update!(error_code: 'internal') }
    ChatwootExceptionTracker.new(e, account: account).capture_exception
  end
end
