# The conversations where the AI is quiet but nothing is left for a person to do
# now: someone attended the pause, the last public message is ours and nothing
# waits for the team. They leave the queue of Atendimento (Crm::Attendance) until
# the customer writes again.
#
# A pause still waits for a person when:
# - it is an alert nobody attended yet (status open);
# - nothing answered the customer since it last changed hands. "Transferir" to a
#   team touches the pause (Crm::AttendanceHandover): what was said before does
#   not count for who has to pick it up now;
# - the AI asked the team something (GiveBack.doubt?) and no person wrote to the
#   customer since then: a macro or a campaign does not answer a question;
# - a case waits for the team.
#
# The rule of one conversation is GiveBack.customer_waiting?; this one reads the
# whole account in two queries, whatever the size of the list.
module Crm::AiAgents::AnsweredPauses
  # A public reply attends the pause by itself, a moment after the message is saved.
  SAME_MOMENT = '5 seconds'.freeze
  LAST_WORD = <<~SQL.squish.freeze
    NOT EXISTS (SELECT 1 FROM messages newer
                WHERE newer.conversation_id = messages.conversation_id AND newer.account_id = messages.account_id
                  AND newer.message_type = :incoming AND newer.private = FALSE AND newer.id > messages.id)
  SQL

  module_function

  def conversation_ids(account)
    answered = pauses(account).group_by(&:conversation_id).select { |_, handoffs| handoffs.all? { |handoff| settled?(handoff) } }.keys
    answered.empty? ? [] : answered - Crm::AiAgents::GiveBack.waiting_case_ids(account, answered)
  end

  def settled?(handoff)
    return false unless handoff.status == 'acknowledged' && handoff.answered

    handoff.person_answered || !Crm::AiAgents::GiveBack.doubt?(handoff)
  end

  # Only the ones the queue would show: active and with nobody assigned.
  def pauses(account)
    CrmAiHandoff.paused.where(account_id: account.id).joins(:conversation)
                .where(conversations: { status: Crm::Attendance::ACTIVE_STATUSES, assignee_id: nil })
                .select('crm_ai_handoffs.*',
                        "EXISTS (#{our_messages.where(LAST_WORD, incoming: Message.message_types[:incoming]).to_sql}) AS answered",
                        "EXISTS (#{our_messages.where(sender_type: 'User').merge(MacroRun.not_sent_by_run).to_sql}) AS person_answered")
  end

  # What reached the customer since the pause last changed hands, less the fixed texts that ask them to wait.
  def our_messages
    fixed_texts = CrmOutboundMessage.where('crm_outbound_messages.conversation_id = crm_ai_handoffs.conversation_id')
                                    .where(source_type: Crm::AiAgents::GiveBack::NOT_ANSWERS).where.not(message_id: nil)
    Message.unscoped.outgoing.not_forwarded.where(private: false).where.not(status: :failed)
           .where('messages.conversation_id = crm_ai_handoffs.conversation_id AND messages.account_id = crm_ai_handoffs.account_id')
           .where("messages.created_at >= crm_ai_handoffs.updated_at - INTERVAL '#{SAME_MOMENT}'")
           .where.not(id: fixed_texts.select(:message_id))
  end
end
