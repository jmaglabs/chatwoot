# A person of the team decides on an action an AI agent waits for
# (CrmAiActionApproval). Approved, it runs once, only while the agent may still
# do it with that tool; what the other system answers is not kept, only whether
# it confirmed. The result goes to a private note of the conversation. Only one
# decision counts, also when two people press at the same time.
class Crm::AiTools::ApprovalDecision
  # code: 'decided' (somebody already did, or it is too old) or 'unavailable' (it can no longer run).
  class Refused < StandardError
    attr_reader :code

    def initialize(code)
      @code = code
      super
    end
  end

  def initialize(approval, user:)
    @approval = approval
    @user = user
  end

  def approve!
    claim!('running')
    raise_unavailable! unless usable?

    outcome = call
    finish!(outcome.status == 'ok' ? 'done' : 'failed', outcome.http_status)
  rescue Refused
    raise
  rescue StandardError
    # It may or may not have reached the other system: never tried again.
    finish!('failed', nil) if @approval.status == 'running'
    raise
  end

  def reject!
    claim!('refused')
    note('refused')
    @approval
  end

  private

  def claim!(status)
    @approval.with_lock do
      raise Refused, 'decided' unless @approval.waiting?

      @approval.update!(status: status, decided_by: @user, decided_at: Time.current)
    end
  end

  def raise_unavailable!
    # Nothing was sent, so the note does not tell the team to check the other system.
    finish!('failed', nil, note_key: 'unavailable')
    raise Refused, 'unavailable'
  end

  def finish!(status, http_status, note_key: status)
    @approval.update!(status: status, http_status: http_status)
    note(note_key)
    @approval
  end

  def agent
    @approval.crm_ai_agent
  end

  def tool
    @approval.crm_ai_tool
  end

  # Nothing changed since the request: the tool is the same and on, and the agent is on and may still use it to act.
  def usable?
    agent&.enabled? && tool.enabled? && tool.updated_at <= @approval.created_at && still_an_action?
  end

  def still_an_action?
    choice = agent.tool_choices.find { |item| item['tool_id'] == tool.id }
    return false if choice.nil?
    return choice['mode'] == 'action' unless tool.mcp?

    entry = tool.mcp_tools.find { |item| item['name'] == @approval.mcp_tool_name }
    entry.present? && (choice['mode'] == 'action' || entry['read_only'] != true)
  end

  def call
    return Crm::AiTools::McpCall.new(tool, @approval.mcp_tool_name, @approval.arguments).perform if tool.mcp?

    Crm::AiTools::HttpCall.new(tool, @approval.arguments).perform
  end

  def note(key)
    return if agent&.agent_bot.nil?

    Crm::AiAgents.add_note(agent, @approval.conversation, "crm_ai_agents.approvals.note_#{key}",
                           action: @approval.label, person: @user.name)
  end
end
