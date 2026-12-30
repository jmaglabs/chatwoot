# The suggestions the AI wrote for one person from their ratings (Crm::Ai::EvaluationCoaching).
# suggestions: [{ 'title' =>, 'text' => }]. requested_at later than generated_at and no error_code:
# a new writing is on its way. last_review_id: the newest rating it had then.
class CrmAiEvaluationCoaching < ApplicationRecord
  belongs_to :account
  belongs_to :user

  validates :user_id, uniqueness: { scope: :account_id }

  def writing?
    error_code.nil? && requested_at.present? && (generated_at.nil? || generated_at < requested_at)
  end
end
