# One answer of an AI agent in the test screen. It builds the same request as a
# real conversation and makes the same provider call, with the key and the
# credits of the account (recorded as feature 'test'), but sends nothing and
# writes nothing: it only says what would happen.
#
# config: what is on the form, saved or not. Without it, the published one.
# messages: { role:, content: }, and for what came from Crm::AiAgents::TestMedia, kind: 'audio' or photo: token.
# answering_id: the agent the test conversation was passed to, when it was.
# transfers: passes already made for the last customer message.
#
# Tools of other systems that only look things up are called for real, with the
# arguments the model chose; tools that change something are never run here.
#
# The reply limit belongs to the inbox: the test uses the one of the first inbox
# where the agent answers, or the usual 20 when it has none, and reports which.
class Crm::AiAgents::TestRun
  class InvalidConversation < StandardError; end

  MAX_MESSAGES = 30
  MAX_CHARS = 2_000
  ROLES = %w[user assistant].freeze

  # [agent with the configuration of the form, its routes, agent that answers now]
  def self.resolve(agent, config, answering_id)
    agent, full_config = Crm::AiAgents::Config.preview!(agent, config || {})
    route_ids = full_config[Crm::AiAgents::Config::ROUTES]
    passed = answering_id.present? && answering_id.to_i != agent.id &&
             CrmAiAgent.with_targets(enabled_ids(agent, route_ids)).include?(answering_id.to_i)
    [agent, route_ids, passed ? CrmAiAgent.find(answering_id) : agent]
  end

  def self.enabled_ids(agent, ids)
    CrmAiAgent.where(account_id: agent.account_id, id: ids, enabled: true).ids
  end

  def initialize(agent:, messages:, config: nil, answering_id: nil, transfers: 0)
    @agent, @route_ids, @answering = self.class.resolve(agent, config, answering_id)
    @messages = clean(messages)
    @transfers = transfers.to_i
    raise InvalidConversation unless @messages.last&.fetch(:role) == 'user'
  end

  def perform
    return report(handoff: handoff('reply_limit', nil, @answering.handoff_message)) if reply_limit_reached?
    return photo_not_accepted if photo_out_of_reach?

    report(**outcome(client.chat(**prompt.request(@messages))))
  end

  private

  def clean(messages)
    kept = Array(messages).select { |message| ROLES.include?(message[:role].to_s) }.last(MAX_MESSAGES)
    photos = kept.pluck(:photo).compact_blank.last(Crm::AiAgents::Media::MAX_PHOTOS)
    kept.filter_map { |message| media_item(message, photos) || text_item(message) }
  end

  def text_item(message)
    content = message[:content].to_s.strip.truncate(MAX_CHARS)
    { role: message[:role].to_s, content: content } if content.present?
  end

  # The same text a real conversation would have (Crm::AiAgents::Media#item).
  def media_item(message, photos)
    return unless message[:role].to_s == 'user'

    text = message[:content].to_s.strip
    return Crm::AiAgents::MediaText.item(lines: [Crm::AiAgents::MediaText.audio(text)], said: [text]) if message[:kind].to_s == 'audio'
    return if message[:photo].blank?

    photo = Crm::AiAgents::TestMedia.photo(@agent.account, message[:photo]) if photos.include?(message[:photo]) && sees_photos?
    line = Crm::AiAgents::MediaText.photo(photo)
    Crm::AiAgents::MediaText.item(lines: [line], said: [], text: text.truncate(MAX_CHARS), images: [photo].compact)
  end

  def sees_photos?
    Crm::AiAgents::Media.sees_photos?(@answering)
  end

  # The agent that received the conversation does not see photos, and the last message is only one.
  def photo_out_of_reach?
    last = @messages.last
    last[:media] && last[:said].blank? && last[:content].include?(Crm::AiAgents::MediaText::PHOTO_NOT_SEEN)
  end

  def photo_not_accepted
    problem = Crm::AiAgents::Media::Problem.new('photo_not_accepted')
    report(error: problem.code, handoff: handoff(problem.handoff_reason, problem.summary, @answering.handoff_message))
  end

  def targets
    return [] if @transfers >= Crm::AiAgents::Responder::MAX_TRANSFERS

    ids = @answering.id == @agent.id ? @route_ids : @answering.routes.pluck(:target_agent_id)
    @targets ||= CrmAiAgent.where(id: self.class.enabled_ids(@agent, ids)).order(:id).to_a
  end

  def reply_limit_reached?
    @messages.count { |message| message[:role] == 'assistant' } >= reply_limit[:value]
  end

  def reply_limit
    @reply_limit ||= begin
      inbox = @agent.answering_inboxes.first
      { value: (inbox || Inbox.new).ai_reply_limit, inbox_name: inbox&.name }
    end
  end

  def client
    Crm::Ai::Client.new(account: @agent.account, feature: 'test', source: @answering, agent: @answering)
  end

  def prompt
    query = Crm::AiAgents::Prompt.recent_customer_text(@messages)
    context = Crm::Ai::Context.new(conversation: Conversation.new(account: @agent.account), query: query, agent: @answering)
    Crm::AiAgents::Prompt.new(agent: @answering, actions: actions, context: context, targets: targets, toolbox: toolbox,
                              came_from: (@agent.name if @transfers.positive? && @answering.id != @agent.id))
  end

  def toolbox
    @toolbox ||= Crm::AiTools::Toolbox.new(agent: @answering, test: true)
  end

  def actions
    @actions ||= Crm::AiAgents::TestActions.new(agent: @answering, inbox_ids: @agent.answering_inboxes.ids)
  end

  # In the order of Crm::AiAgents::Responder#handle_result.
  def outcome(result)
    details = { usage: result.usage, error: result.blocked_reason || result.error_code }
    return details.merge(handoff: handoff('ai_unavailable', nil, nil)) unless result.ok?
    return details.merge(error: 'tool_failed', handoff: tool_failed) if toolbox.failed?

    result = Crm::AiAgents::HandoffChoice.new(agent: @answering, actions: actions,
                                              customer_text: Crm::AiAgents::Prompt.recent_customer_text(@messages)).apply(result)
    details.merge(answer(result)).merge(actions: actions.proposals(result.tool_calls))
  end

  def answer(result)
    call = call_arguments(result, Crm::AiAgents::HandoffTool)
    if call
      reason = Crm::AiAgents::HandoffTool.normalize_reason(call['reason'])
      return { handoff: handoff(reason, call['summary'], Crm::AiAgents::HandoffTool.customer_message(@answering, call['reason'])) }
    end

    call = call_arguments(result, Crm::AiAgents::TransferTool) if targets.any?
    return transfer(call) if call
    return { error: 'empty_reply', handoff: handoff('ai_unavailable', nil, nil) } if result.content.blank?

    { reply: result.content.to_s.strip }
  end

  def tool_failed
    reason = Crm::AiAgents::HandoffTool::TOOL_FAILED
    handoff(reason, nil, Crm::AiAgents::HandoffTool.customer_message(@answering, reason))
  end

  def call_arguments(result, tool)
    call = result.tool_calls.find { |item| item[:name].to_s == tool.tool_name }
    call && call[:arguments].to_h.stringify_keys
  end

  def transfer(arguments)
    target = targets.find { |item| item.id == arguments['agent_id'].to_s.strip.to_i }
    return { error: 'invalid_transfer', handoff: handoff('ai_unavailable', nil, nil) } if target.nil?

    { transfer: { agent_id: target.id, agent_name: target.name, summary: arguments['summary'].to_s.strip.presence } }
  end

  def handoff(reason, summary, message)
    { reason: reason, summary: summary.to_s.strip.presence, message: message.presence }
  end

  def report(usage: nil, **details)
    {
      agent_id: @answering.id, agent_name: @answering.name, reply_limit: reply_limit,
      reply: nil, handoff: nil, transfer: nil, actions: [], error: nil, tools: (@toolbox&.results || []),
      model: usage&.model, input_tokens: usage&.input_tokens.to_i, output_tokens: usage&.output_tokens.to_i,
      cost_cents: usage&.cost_cents.to_f, latency_ms: usage&.latency_ms
    }.merge(details)
  end
end
