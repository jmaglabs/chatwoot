# "Nenhum" in the inbox settings: nothing answers on its own in this inbox any
# more. Removes what is connected here (chatbots, internal AI agent or router, the
# external bot and Dialogflow), never the chatbots, agents or bots themselves, which stay in their
# other inboxes, and gives the conversations they were answering to the team.
#
# Follow-ups, campaigns, automation rules, greeting and out-of-office messages
# are not an automation mode and keep working.
class Inboxes::AutomationOffService
  pattr_initialize [:inbox!]

  def perform
    ActiveRecord::Base.transaction do
      CrmChatbotInbox.where(inbox_id: inbox.id).destroy_all
      CrmAiAgentInbox.where(inbox_id: inbox.id).destroy_all
      CrmAiRouterInbox.where(inbox_id: inbox.id).destroy_all
      AgentBotInbox.where(inbox_id: inbox.id).delete_all
      turn_off_dialogflow
      detach_bots_from_conversations
      cancel_queued_answers
    end
    Inboxes::ReleaseBotConversationsJob.perform_later(inbox.id)
    # Again later, for a conversation created while this was running.
    Inboxes::ReleaseBotConversationsJob.schedule(inbox.id)
  end

  private

  # rubocop:disable Rails/SkipsModelValidations

  # A hook whose saved settings are no longer valid must be turned off too.
  def turn_off_dialogflow
    inbox.hooks.where(app_id: 'dialogflow').enabled.update_all(status: Integrations::Hook.statuses[:disabled], updated_at: Time.current)
  end

  # A bot set as the assignee of a conversation receives its messages even
  # when it is not connected to the inbox (see AgentBotListener).
  def detach_bots_from_conversations
    inbox.conversations.where.not(assignee_agent_bot_id: nil).where.not(status: :resolved)
         .update_all(assignee_agent_bot_id: nil, ai_assignee_type: nil, updated_at: Time.current)
  end

  def cancel_queued_answers
    CrmOutboundMessage.queued.where(inbox_id: inbox.id, source_type: Crm::AiAgents::WAITING_SOURCES)
                      .update_all(status: CrmOutboundMessage.statuses[:cancelled], updated_at: Time.current)
  end
  # rubocop:enable Rails/SkipsModelValidations
end
