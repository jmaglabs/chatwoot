# Runs the flow on the editor like a customer would, without sending anything
# and without touching conversations or contacts (Crm::Chatbots::TestWorld).
# The editor keeps `state` between the answers typed in the test.
class Crm::Chatbots::Tester
  EVENTS = %w[start reply wake].freeze
  TEXT_MAX = 1000
  STATE_MAX = 50.kilobytes
  # Blocks the test can wait on, by the phase it waits in.
  PHASE_BLOCKS = { 'asked' => %w[menu question], 'paused' => %w[wait], 'held' => nil }.freeze

  class Invalid < StandardError; end

  def initialize(chatbot, flow:, state: nil)
    @chatbot = chatbot
    @editor_flow = Crm::Chatbots::Flow.new(flow)
    @state = state.is_a?(Hash) ? state : {}
    raise Invalid if @state.to_json.bytesize > STATE_MAX
  end

  def call(event, text: nil)
    raise Invalid unless EVENTS.include?(event)

    @state = {} if event == 'start'
    world = Crm::Chatbots::TestWorld.new(account: @chatbot.account, memory: memory, flows: { @chatbot.id => @editor_flow })
    flow = flow_in_use(world)
    check_state(flow) unless event == 'start'
    engine = Crm::Chatbots::Engine.new(flow: flow, state: engine_state, world: world)
    result = run(engine, event, text)
    answer(engine, world, result)
  end

  private

  # The flow may have changed on the editor since the test stopped: then the
  # test must start again.
  def check_state(flow)
    phase = engine_state['phase']
    raise Invalid unless PHASE_BLOCKS.key?(phase)

    block = engine_state['block'].is_a?(String) ? flow.block(engine_state['block']) : nil
    raise Invalid unless block.is_a?(Hash)

    types = PHASE_BLOCKS[phase]
    raise Invalid if types&.exclude?(block['type'])
  end

  def run(engine, event, text)
    case event
    when 'start' then engine.start
    when 'wake' then engine.wake
    else
      raise Invalid if text.blank? || text.length > TEXT_MAX

      engine.reply(Crm::Chatbots::Engine::Reply.new(texts: [text], early: false))
    end
  end

  def memory
    value = @state['memory']
    return {} unless value.is_a?(Hash)

    value.slice('chatbot_id', 'fields', 'labels').select { |_key, item| [Hash, Array, Integer].any? { |kind| item.is_a?(kind) } }
  end

  def engine_state
    value = @state['engine']
    value.is_a?(Hash) ? value : {}
  end

  def flow_in_use(world)
    chatbot_id = world.memory['chatbot_id']
    return @editor_flow if chatbot_id.nil? || chatbot_id == @chatbot.id

    other = CrmChatbot.find_by(id: chatbot_id, account_id: @chatbot.account_id)
    other ? Crm::Chatbots::Flow.new(other.current_flow) : @editor_flow
  end

  def answer(engine, world, result)
    waiting = result.kind == :waiting
    {
      messages: world.messages,
      notes: world.notes,
      outcome: outcome(result, waiting ? engine.state['phase'] : nil),
      block_id: waiting ? engine.state['block'] : nil,
      chatbot_id: world.memory['chatbot_id'] || @chatbot.id,
      # A finished test starts again from the beginning.
      state: waiting ? { 'engine' => engine.state, 'memory' => world.memory } : nil
    }
  end

  # phase, while waiting: asked (for the customer) or paused (a wait block).
  def outcome(result, phase)
    {
      kind: result.kind.to_s,
      phase: phase,
      wake_at: result.wake_at&.iso8601,
      reason: result.reason,
      team: result.team_id && Team.find_by(id: result.team_id, account_id: @chatbot.account_id)&.name,
      agent: result.user_id && @chatbot.account.users.find_by(id: result.user_id)&.available_name
    }.compact
  end
end
