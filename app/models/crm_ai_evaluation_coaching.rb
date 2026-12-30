# The suggestions the AI wrote for one person from their ratings (Crm::Ai::EvaluationCoaching).
# suggestions: [{ 'title' =>, 'text' => }]. requested_at later than generated_at and no error_code:
# a new writing is on its way. last_review_id: the newest rating it had then.
# One per person and account, held by the unique index (create_or_find_by! relies on it).
class CrmAiEvaluationCoaching < ApplicationRecord
  belongs_to :account
  belongs_to :user

  def writing?
    error_code.nil? && requested_at.present? && (generated_at.nil? || generated_at < requested_at)
  end
end
