# Chatbots: flows of messages, menus, questions and actions that answer the
# customer in the chosen inboxes before (or instead of) the AI agents.
#
#   CrmChatbotListener -> MessageJob -> Inbound -> Runner -> Engine
#
# - Inbound decides who takes a customer message: the run in progress, a chatbot
#   whose trigger matches or, without one, the AI agents or the team;
# - Runner moves one conversation, under its lock and in one transaction;
# - Engine walks the flow and knows nothing about records (the test on the
#   editor uses the same engine with a world that sends nothing).
#
# Every message goes out through Crm::Outbound (source_id = run id).
module Crm::Chatbots
  OUTBOUND_SOURCE = 'chatbot'.freeze
  HUMAN_TOOK_OVER = 'human_took_over'.freeze
  # How a follow-up started by an action of a chatbot shows in its history.
  FOLLOWUP_START_REASON = 'chatbot'.freeze

  # The chatbot (not the AI agents) answers the customer's next message.
  def self.in_charge?(conversation)
    conversation.pending? && conversation.assignee_id.nil? && conversation.inbox&.chatbot_active? &&
      !CrmChatbotRun.ai_in_charge?(conversation) && !Conversations::PendingRule.passed_to_team?(conversation)
  end

  def self.run_for(conversation)
    CrmChatbotRun.active.find_by(conversation_id: conversation.id)
  end

  # Why a queued message of a chatbot must not go out any more, or nil. What was
  # said before passing the conversation on, or before closing it, still goes out.
  def self.delivery_skip_reason(outbound, conversation)
    run = CrmChatbotRun.find_by(id: outbound.source_id, conversation_id: conversation.id)
    return 'chatbot_stopped' if run.nil? || run.cancelled?

    HUMAN_TOOK_OVER if run.waiting? && (conversation.assignee_id.present? || !conversation.pending?)
  end
end
