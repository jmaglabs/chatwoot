# Passes a conversation from the AI agent to people: records the handoff
# (which pauses the AI there), assigns the configured team/agent, opens the
# conversation, adds a private note and queues the optional customer message
# through Crm::Outbound (AI bubbles still waiting are cancelled first). Spam and
# other robots get no message at all, and leave no question for the team to answer.
class Crm::AiAgents::Handoff
  attr_reader :handoff

  # details: summary:, pending_question: (Crm::AiAgents::PendingQuestion),
  # customer_message: (sent once per source_message:), machine_written: (the AI wrote that message)
  def initialize(agent:, conversation:, reason:, **details)
    @agent = agent
    @conversation = conversation
    @reason = reason
    @summary = details[:summary]
    @pending_question = Crm::AiAgents::PendingQuestion.clean(details[:pending_question]) unless silent?
    @customer_message = details[:customer_message]
    @source_message = details[:source_message]
    @machine_written = details[:machine_written]
  end

  def perform
    return if CrmAiHandoff.paused_for?(@conversation)

    @handoff = CrmAiHandoff.create!(account_id: @conversation.account_id, conversation: @conversation, crm_ai_agent: @agent,
                                    reason: @reason, summary: @summary, pending_question: @pending_question,
                                    status: 'open')
    Crm::AiAgents.cancel_queued(@conversation)
    send_customer_message
    add_private_note
    assign_people
    open_conversation
    @handoff
  end

  private

  def silent?
    CrmAiHandoff::SILENT_REASONS.include?(@reason)
  end

  def bot
    @agent&.agent_bot
  end

  def send_customer_message
    return if silent? || bot.nil? || @source_message.nil?

    away = Crm::AiAgents::HumanAway.for(@conversation)
    content = customer_text(away)
    return if content.blank? || Crm::AiAgents.answered?(@conversation, @source_message.id)

    Crm::AiAgents.send_to_customer(agent: @agent, conversation: @conversation, content: content,
                                   source_message_id: @source_message.id, handoff: true,
                                   machine_written: @machine_written && away.nil?)
  end

  # While nobody of the team is there (aba Saudação e horários of the inbox), the
  # customer is told that and when the team returns, not that a person comes now.
  def customer_text(away)
    away ? Crm::AiAgents::HumanAway.customer_text(away, @conversation.inbox) : @customer_message
  end

  def add_private_note
    return if bot.nil?

    Messages::MessageBuilder.new(bot, @conversation, { content: note_text, private: true, message_type: :outgoing,
                                                       source_id: "#{Crm::AiAgents::NOTE_SOURCE_PREFIX}#{@handoff.id}",
                                                       machine_written: true }).perform
  end

  def note_text
    locale = @conversation.account.locale.to_s
    I18n.with_locale(I18n.locale_available?(locale) ? locale : I18n.default_locale) do
      reason = I18n.t("crm_ai_agents.handoff.reasons.#{@reason}")
      text = I18n.t('crm_ai_agents.handoff.note', agent: @agent&.name.to_s, reason: reason)
      @handoff.summary.present? ? "#{text}\n\n#{I18n.t('crm_ai_agents.handoff.summary')}: #{@handoff.summary}" : text
    end
  end

  def assign_people
    return if @agent.nil?

    attrs = {}
    attrs[:team_id] = @agent.handoff_team_id if @agent.handoff_team_id.present? && @conversation.team_id.blank?
    attrs[:assignee_id] = @agent.handoff_assignee_id if assignee_allowed?
    @conversation.update!(attrs) if attrs.any?
  end

  def assignee_allowed?
    @agent.handoff_assignee_id.present? && @conversation.assignee_id.blank? &&
      @conversation.inbox.members.exists?(id: @agent.handoff_assignee_id)
  end

  def open_conversation
    if @conversation.pending?
      @conversation.bot_handoff!
    elsif !@conversation.open?
      @conversation.open!
    end
  end
end
