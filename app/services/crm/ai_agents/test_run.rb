# One answer of an AI agent in the test screen. It builds the same request as a
# real conversation and makes the same provider call, with the key and the
# credits of the account (recorded as feature 'test'), but sends nothing and
# writes nothing: it only says what would happen.
#
# config: what is on the form, saved or not. Without it, the published one.
# messages: { role:, content: }, and for what came from Crm::AiAgents::TestMedia, kind: 'audio', photo: token, pdf: token or
# video: token.
# answering_id: the agent the test conversation was passed to, when it was.
# transfers: passes already made for the last customer message.
#
# A question to a colleague is asked for real, and shown with its answer.
#
# Tools of other systems that only look things up are called for real, with the
# arguments the model chose; tools that change something are never run here.
#
# A robot that repeats itself is noticed here too (Crm::AiAgents::RobotGuard), but
# not one that only answers too fast: a test has no times.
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
    robot = Crm::AiAgents::RobotGuard.new(@messages.map { |item| { role: item[:role], text: (item[:content] unless item[:media]) } }).signal
    return report(handoff: handoff('possible_bot', robot.summary(@agent.account), nil)) if robot
    return not_accepted(out_of_reach) if out_of_reach

    report(**outcome(client.chat(**prompt.request(@messages))))
  end

  private

  def clean(messages)
    kept = Array(messages).select { |message| ROLES.include?(message[:role].to_s) }.last(MAX_MESSAGES)
    remember_files(kept)
    @file_alone = kept.last.present? && kept.last[:content].to_s.strip.blank?
    kept.filter_map { |message| media_item(message) || text_item(message) }
  end

  # The files of the test that still go along with the answer.
  def remember_files(kept)
    @photos = kept.pluck(:photo).compact_blank.last(Crm::AiAgents::Media::MAX_PHOTOS)
    @pdfs = kept.pluck(:pdf).compact_blank.last(Crm::AiAgents::MediaPdfs::MAX_PDFS)
    @videos = kept.pluck(:video).compact_blank.last(Crm::AiAgents::MediaVideos::MAX_VIDEOS)
  end

  def text_item(message)
    content = message[:content].to_s.strip.truncate(MAX_CHARS)
    { role: message[:role].to_s, content: content } if content.present?
  end

  # The same text a real conversation would have (Crm::AiAgents::Media#item).
  def media_item(message)
    return unless message[:role].to_s == 'user'

    text = message[:content].to_s.strip
    return Crm::AiAgents::MediaText.item(lines: [Crm::AiAgents::MediaText.audio(text)], said: [text]) if message[:kind].to_s == 'audio'

    line, images, said = file_item(message)
    Crm::AiAgents::MediaText.item(lines: [line], said: Array(said), text: text.truncate(MAX_CHARS), images: images) if line
  end

  # [line of Crm::AiAgents::MediaText, images, what is said in it]
  def file_item(message)
    return photo(message[:photo]) if message[:photo].present?
    return video(message[:video]) if message[:video].present?

    pdf(message[:pdf])
  end

  # [line of Crm::AiAgents::MediaText, images]
  def photo(token)
    found = Crm::AiAgents::TestMedia.photo(@agent.account, token) if @photos.include?(token) && Crm::AiAgents::Media.sees_photos?(@answering)
    [Crm::AiAgents::MediaText.photo(found), [found].compact]
  end

  def pdf(token)
    return if token.blank?
    return [Crm::AiAgents::MediaText::PDF_NOT_READ, []] unless @pdfs.include?(token)

    found = Crm::AiAgents::TestMedia.pdf(@agent.account, token)
    content = found['content'] unless found['content']['scan']
    pictures = sees_scans? ? found['pictures'].first(Crm::AiAgents::MediaPdfs::MAX_PICTURES / @pdfs.size) : []
    [Crm::AiAgents::MediaText.pdf(found['name'], content, pictures.size), pictures]
  end

  def video(token)
    return [Crm::AiAgents::MediaText::VIDEO_NOT_SEEN, []] unless @videos.include?(token)

    found = Crm::AiAgents::TestMedia.video(@agent.account, token)
    said = (found.words if found.words.is_a?(String))
    seen = found if @answering.see_videos? && Crm::AiAgents::Media.model_sees_images?(@answering)
    [Crm::AiAgents::MediaText.video(seen, said), seen ? seen.frames : [], said]
  end

  def sees_scans?
    @answering.read_pdfs? && Crm::AiAgents::Media.model_sees_images?(@answering)
  end

  # The agent that received the conversation does not read photos, PDFs or videos, and the last message is only one.
  def out_of_reach
    last = @messages.last
    return unless last[:media]
    # What another agent heard of a video does not make up for not seeing it.
    return 'video_not_accepted' if @file_alone && last[:content].start_with?(Crm::AiAgents::MediaText::VIDEO_UNSEEN)
    return if last[:said].present?

    { Crm::AiAgents::MediaText::PHOTO_NOT_SEEN => 'photo_not_accepted', Crm::AiAgents::MediaText::PDF_NOT_READ => 'pdf_not_accepted' }[last[:content]]
  end

  def not_accepted(code)
    problem = Crm::AiAgents::Media::Problem.new(code)
    report(error: problem.code, handoff: handoff(problem.handoff_reason, problem.summary, @answering.handoff_message))
  end

  def targets
    return [] if @transfers >= Crm::AiAgents::Responder::MAX_TRANSFERS

    ids = @answering.id == @agent.id ? @route_ids : @answering.routes.pluck(:target_agent_id)
    @targets ||= CrmAiAgent.where(id: self.class.enabled_ids(@agent, ids)).order(:id).to_a
  end

  def client
    Crm::Ai::Client.new(account: @agent.account, feature: 'test', source: @answering, agent: @answering)
  end

  def prompt
    query = Crm::AiAgents::Prompt.recent_customer_text(@messages)
    context = Crm::Ai::Context.new(conversation: Conversation.new(account: @agent.account), query: query, agent: @answering)
    Crm::AiAgents::Prompt.new(agent: @answering, actions: actions, context: context, targets: targets, toolbox: toolbox,
                              consultant: consultation.tool_for(@answering), came_from: came_from)
  end

  def came_from
    @agent.name if @transfers.positive? && @answering.id != @agent.id
  end

  def consultation
    @consultation ||= Crm::AiAgents::Consultation.new(account: @agent.account, feature: 'test')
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

  # The tokens and the cost of the answer and of the question to a colleague.
  def spent(usage)
    usages = [usage, *consults.map(&:usage)].compact
    { input_tokens: usages.sum(&:input_tokens), output_tokens: usages.sum(&:output_tokens), cost_cents: usages.sum(&:cost_cents).to_f }
  end

  def consults
    @consultation&.entries.to_a
  end

  def report(usage: nil, **details)
    {
      agent_id: @answering.id, agent_name: @answering.name,
      reply: nil, handoff: nil, transfer: nil, actions: [], error: nil, tools: (@toolbox&.results || []),
      consults: consults.map { |entry| entry.to_h.except(:usage) },
      model: usage&.model, latency_ms: usage&.latency_ms, **spent(usage)
    }.merge(details)
  end
end
