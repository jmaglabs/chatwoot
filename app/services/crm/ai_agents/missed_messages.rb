# The conversations of an AI inbox where the customer wrote last and the AI never
# took their message: it came before the agent was put in the inbox (or was
# turned on), or it is something no agent reads (an audio, a file). The AI only
# answers the next message, so until then nobody has the conversation and it
# waits for a person (Crm::AttendanceWaiting).
#
# waiting_since alone does not say that a customer waits: every conversation is
# created with it, also an empty one or one we started (Conversations::WaitingForReply).
#
# Every message the AI takes leaves a CrmAiRun, also when it is closed and
# answers at the next opening. Who gave the conversation back to the AI while
# the customer waited chose to leave it there.
module Crm::AiAgents::MissedMessages
  # The AI starts seconds after the message; the rest is room for a busy queue.
  GRACE = 2.minutes

  TAKEN = <<~SQL.squish.freeze
    EXISTS (SELECT 1 FROM crm_ai_runs runs
            WHERE runs.conversation_id = conversations.id AND runs.created_at >= conversations.waiting_since)
  SQL
  GIVEN_BACK = <<~SQL.squish.freeze
    EXISTS (SELECT 1 FROM crm_ai_handoffs handoffs
            WHERE handoffs.conversation_id = conversations.id AND handoffs.released_at >= conversations.waiting_since)
  SQL

  def self.in(conversations)
    missed = conversations.where(waiting_since: ..GRACE.ago).where("NOT #{TAKEN}").where("NOT #{GIVEN_BACK}")
    Conversations::WaitingForReply.apply(missed)
  end
end
