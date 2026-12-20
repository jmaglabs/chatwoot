# The customer's doubt the AI could not answer, in one short line written by the
# AI in the handoff or open_case tool. Older rows have none; the line then comes
# from the summary (see Crm::AiAgents::PendingQuestion).
class AddPendingQuestionToHandoffsAndCases < ActiveRecord::Migration[7.1]
  def change
    add_column :crm_ai_handoffs, :pending_question, :string, limit: 160
    add_column :support_cases, :pending_question, :string, limit: 160
  end
end
