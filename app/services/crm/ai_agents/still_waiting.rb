# The customer keeps writing after the AI passed the conversation to the team and
# nobody of the team answered yet. The AI still does not answer the matter, but
# tells them it was already passed on, so they are not left without a word: a
# fixed text (no AI call), at most once every EVERY while they insist. Nothing for
# spam and robots, nor after someone of the team takes or answers the conversation.
# The notice answers nobody: the conversation keeps counting as unanswered.
class Crm::AiAgents::StillWaiting
  EVERY = 30.minutes
  # They were just told: an "ok, obrigado" right after the pass is not insisting.
  QUIET = 3.minutes
  # Marks the notice, in the payload of its queue row and in the attributes of the message.
  PAYLOAD_KEY = 'still_waiting'.freeze
  # Passes to the team that are not told again: spam and robots get nothing, and a chatbot is not the AI.
  NOT_TOLD = [*CrmAiHandoff::SILENT_REASONS, 'chatbot'].freeze

  # The open pass to the team that nobody of the team took or answered, or nil.
  def self.waiting_handoff(conversation)
    return if conversation.resolved? || conversation.snoozed?

    handoff = CrmAiHandoff.alerts.where(conversation_id: conversation.id).recent_first.first
    return if handoff.nil? || NOT_TOLD.include?(handoff.reason) || someone_has_it?(conversation, handoff)

    handoff unless team_wrote?(conversation, handoff.created_at)
  end

  # "Atribuir a mim" or an admin choosing somebody leaves the alert open where conversations
  # are not born pending. The person the agent passes to is nobody taking it yet.
  def self.someone_has_it?(conversation, handoff)
    conversation.assignee_id.present? && conversation.assignee_id != handoff.crm_ai_agent&.handoff_assignee_id
  end

  # Also from the phone, which leaves the alert open.
  def self.team_wrote?(conversation, since)
    messages = conversation.messages.outgoing.not_forwarded.where(private: false, created_at: since..).where.not(status: :failed)
    messages.reorder(nil).merge(MacroRun.not_sent_by_run).where(Crm::AiAgents::GiveBack::PERSON_WROTE).exists?
  end

  # Why a queued notice must not go out any more, or nil.
  def self.delivery_skip_reason(conversation)
    return Crm::AiAgents::HUMAN_TOOK_OVER if waiting_handoff(conversation).nil?
    return CrmContactAiBlock::CODE if Crm::AiAgents.contact_ai_blocked?(conversation)

    Crm::AiAgents::TURNED_OFF unless Crm::AiAgents.active_for_inbox?(conversation.inbox)
  end

  def initialize(message)
    @message = message
    @conversation = Conversation.find(message.conversation_id)
  end

  def perform
    return unless @message.incoming? && !@message.private?
    return unless AccountModules.enabled?(@conversation.account, 'ai_agents')

    # Two messages in a row must not get two notices.
    @conversation.with_lock do
      @conversation.reload
      tell if due?
    end
  end

  private

  # Only what was written after the conversation was passed on: the message that caused it has its answer.
  def due?
    handoff = self.class.waiting_handoff(@conversation)
    return false if handoff.nil? || @message.created_at <= handoff.created_at + QUIET

    !told_since?([handoff.created_at, EVERY.ago].max) && !kept_from_ai?
  end

  def told_since?(time)
    CrmOutboundMessage.counting.where(conversation_id: @conversation.id, source_type: Crm::AiAgents::HANDOFF_SOURCE, created_at: time..)
                      .exists?(['payload @> ?', { PAYLOAD_KEY => true }.to_json])
  end

  def kept_from_ai?
    Crm::AiAgents.contact_ai_blocked?(@conversation) || ContactBlacklist.blocked?(@conversation.contact)
  end

  def tell
    bot = CrmAiAgent.for_conversation(@conversation)&.agent_bot
    return if bot.nil? || Crm::AiAgents.answered?(@conversation, @message.id)

    Crm::Outbound.enqueue(conversation: @conversation, content: text, source_type: Crm::AiAgents::HANDOFF_SOURCE,
                          source_id: @message.id, sender: bot, payload: { PAYLOAD_KEY => true })
  end

  # While nobody of the team is there, it also says when they are back.
  def text
    away = Crm::AiAgents::HumanAway.for(@conversation)
    returns = Crm::AiAgents::HumanAway.until_text(away, @conversation.inbox)

    Crm::AiAgents.in_account_language(@conversation.account) do
      next I18n.t('crm_ai_agents.still_waiting.here') if away.nil?

      returns ? I18n.t('crm_ai_agents.still_waiting.away_until', until: returns) : I18n.t('crm_ai_agents.still_waiting.away')
    end
  end
end
