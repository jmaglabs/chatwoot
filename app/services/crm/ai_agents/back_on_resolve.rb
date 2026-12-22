# Resolving a conversation that a person had taken from the AI gives it back to
# the AI (request of 21/12/2026), whatever resolved it: the button, a macro, an
# automation or the bulk action (all of them fire CONVERSATION_RESOLVED).
#
# On resolve (CrmAiAgentListener#conversation_resolved) the pauses are released
# and the conversation gets the activity "Given back to the AI on resolve". The
# assignee stays until the customer writes again (Message#reopen_resolved_conversation):
# the resolution reports, the webhooks and the CSAT still read who resolved it.
# When the customer writes again, the conversation goes back to pending with
# nobody assigned, so the AI answers (Crm::AiAgents::TurnGuard).
#
# Nothing is given back when the inbox has no active AI agent (or the module is
# off), when the contact has the AI blocked (CrmContactAiBlock), or when the
# customer asked for a person and nobody attended that alert yet: then the
# customer still waits for a person, and the pause stays.
module Crm::AiAgents::BackOnResolve
  module_function

  def resolved(conversation)
    return if customer_waits_for_person?(conversation)

    paused = CrmAiHandoff.paused.where(conversation_id: conversation.id)
    taken = conversation.assignee_id.present? || paused.exists?
    paused.find_each(&:release!)
    record_activity(conversation) if taken && gives_back?(conversation)
  end

  # The active-bot branch of a customer message that reopens a resolved conversation.
  def reopen(conversation)
    if conversation.assignee_id.present? && gives_back?(conversation) && !CrmAiHandoff.paused_for?(conversation)
      conversation.update!(assignee: nil, status: :pending)
    else
      conversation.pending!
    end
  end

  def gives_back?(conversation)
    AccountModules.enabled?(conversation.account, 'ai_agents') &&
      Crm::AiAgents.active_for_inbox?(conversation.inbox) &&
      !Crm::AiAgents.contact_ai_blocked?(conversation)
  end

  def customer_waits_for_person?(conversation)
    CrmAiHandoff.alerts.exists?(conversation_id: conversation.id, reason: 'customer_asked')
  end

  def record_activity(conversation)
    content = Crm::AiAgents.in_account_language(conversation.account) { I18n.t('crm_ai_agents.activity.given_back_on_resolve') }
    Conversations::ActivityMessageJob.perform_later(
      conversation,
      { account_id: conversation.account_id, inbox_id: conversation.inbox_id, message_type: :activity, content: content }
    )
  end
end
