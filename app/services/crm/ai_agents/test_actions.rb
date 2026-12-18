# Actions of an AI agent under test: the same tools and the same choices in
# the prompt, read from the funnels of its inboxes, but every call is only
# described. Nothing is written and nothing of a real conversation is read.
class Crm::AiAgents::TestActions < Crm::AiAgents::Actions
  def initialize(agent:, inbox_ids:)
    super(agent: agent, conversation: Conversation.new(account: agent.account))
    @inbox_ids = inbox_ids
  end

  # What the agent would do: [{ action:, detail:, valid: }].
  def proposals(tool_calls)
    requested(tool_calls).map do |call|
      detail = describe(call[:name].to_s, call[:arguments].to_h.stringify_keys)
      { action: call[:name].to_s, detail: detail, valid: detail.present? }
    end
  end

  def apply(_tool_calls)
    raise NotImplementedError, 'a test never applies actions'
  end

  private

  # The stage, the case text or the follow-up the call names; nil when it names none.
  def describe(name, arguments)
    case name
    when 'move_card' then stage_named(arguments['stage_id'])
    when 'open_case' then arguments.values_at('title', 'details').map { |text| text.to_s.squish.truncate(300) }.compact_blank.join(': ').presence
    else active_flows.find { |item| item.id == integer(arguments['flow_id']) }&.name
    end
  end

  def stage_named(id)
    stage = movable_stages.find { |item| item.id == integer(id) }
    stage_label(stage) if stage
  end

  def movable_funnels
    @movable_funnels ||= CrmFunnel.where(account_id: @agent.account_id, id: CrmFunnelInbox.where(inbox_id: @inbox_ids).select(:funnel_id))
                                  .includes(:stages).order(:id).limit(MAX_FUNNELS).to_a
  end

  def current_cards_line
    'This conversation has no card yet; move_card creates it.'
  end

  def open_case_record = nil
  def waiting_case = nil
  def running_runs = CrmFollowupRun.none
end
