# Passes a conversation from the AI agent to people: records the handoff
# (which pauses the AI there), assigns the configured team/agent, opens the
# conversation, adds a private note and sends the optional customer message.
class Crm::AiAgents::Handoff
  attr_reader :handoff

  # details: summary:, customer_message: (sent once per source_message:)
  def initialize(agent:, conversation:, reason:, **details)
    @agent = agent
    @conversation = conversation
    @reason = reason
    @summary = details[:summary]
    @customer_message = details[:customer_message]
    @source_message = details[:source_message]
  end

  def perform
    return if CrmAiHandoff.paused_for?(@conversation)

    @handoff = CrmAiHandoff.create!(account_id: @conversation.account_id, conversation: @conversation, crm_ai_agent: @agent,
                                    reason: @reason, summary: @summary, status: 'open')
    send_customer_message
    add_private_note
    assign_people
    open_conversation
    @handoff
  end

  private

  def bot
    @agent&.agent_bot
  end

  def send_customer_message
    return if bot.nil? || @customer_message.blank? || @source_message.nil?

    source_id = Crm::AiAgents.message_source_id(@source_message.id)
    return if @conversation.messages.exists?(source_id: source_id)

    Messages::MessageBuilder.new(bot, @conversation, { content: @customer_message, source_id: source_id, message_type: :outgoing }).perform
  end

  def add_private_note
    return if bot.nil?

    Messages::MessageBuilder.new(bot, @conversation, { content: note_text, private: true, message_type: :outgoing,
                                                       source_id: "#{Crm::AiAgents::NOTE_SOURCE_PREFIX}#{@handoff.id}" }).perform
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
