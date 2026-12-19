require 'rails_helper'

RSpec.describe Crm::Chatbots::Engine do
  # Says and does everything in memory.
  let(:world_class) do
    Class.new do
      attr_accessor :met, :other, :flows, :lost, :closed, :blocked
      attr_reader :said, :acted, :saved

      def initialize
        @said = []
        @acted = []
        @saved = {}
        @flows = {}
      end

      def now = Time.zone.local(2026, 12, 19, 10)
      def account = nil
      def rule?(rule) = met.include?(rule['label'])
      def act(action) = @acted << action['type']
      def save_field(field, value) = @saved[field] = value
      def reached?(_id) = !lost
      def chatbot_for(_texts) = other
      def open_chatbot(id) = flows[id]
      def default_error(_block) = 'Não entendi.'

      def say(text, options: nil, **)
        raise Crm::Chatbots::Engine::OnHold if closed
        raise Crm::Chatbots::Engine::CannotSend if blocked

        @said << (options ? [text, options] : text)
        @said.size
      end
    end
  end
  let(:world) { world_class.new }
  let(:state) { {} }

  def flow(*blocks)
    Crm::Chatbots::Flow.new('start' => blocks.first['id'], 'blocks' => blocks, 'triggers' => [])
  end

  def block(id, type, **details)
    { 'id' => id, 'type' => type }.merge(details.stringify_keys)
  end

  def menu(**details)
    block('menu', 'menu', text: 'Escolha', options: [{ 'title' => 'Vendas', 'next' => 'sales' }, { 'title' => 'Suporte', 'next' => nil }], **details)
  end

  def engine(flow, state = {})
    described_class.new(flow: flow, state: state, world: world)
  end

  def said(*texts, early: false)
    described_class::Reply.new(texts: texts, early: early)
  end

  it 'walks until the end, saying each message once' do
    walk = engine(flow(block('a', 'message', text: 'Oi', next: 'b'), block('b', 'message', text: 'Tudo bem?', next: 'c'),
                       block('c', 'end', text: 'Tchau')))

    expect(walk.start.kind).to eq(:completed)
    expect(world.said).to eq(['Oi', 'Tudo bem?', 'Tchau'])
  end

  it 'passes the conversation on when an exit goes nowhere, and fails when its block is missing' do
    expect(engine(flow(block('a', 'message', text: 'Oi'))).start.kind).to eq(:default)
    expect(engine(flow(block('a', 'message', text: 'Oi', next: 'gone'))).start).to have_attributes(kind: :failed, reason: 'block_missing')
  end

  it 'stops a flow that goes round and round' do
    quiet = engine(flow(block('a', 'condition', match: 'all', rules: [], next: 'a')))
    expect(quiet.start).to have_attributes(kind: :failed, reason: 'too_many_steps')

    noisy = engine(flow(block('a', 'message', text: 'Oi', next: 'a')))
    expect(noisy.start).to have_attributes(kind: :failed, reason: 'too_many_messages')
    expect(world.said.size).to eq(described_class::MAX_UNANSWERED)
  end

  it 'stops a loop of pauses, which never reaches the step limit in one pass' do
    loop_flow = flow(block('a', 'message', text: 'Oi', next: 'w'), block('w', 'wait', amount: 1, unit: 'minutes', next: 'a'))
    walk = engine(loop_flow)
    result = walk.start
    passes = 0
    while result.kind == :waiting
      walk = engine(loop_flow, walk.state)
      result = walk.wake
      passes += 1
    end

    expect(result).to have_attributes(kind: :failed, reason: 'too_many_messages')
    expect(passes).to be <= described_class::MAX_UNANSWERED
  end

  describe 'a menu' do
    let(:menu_flow) do
      flow(menu(failed_next: 'help', timeout_next: 'late'), block('sales', 'ai'), block('help', 'team', team_id: 3), block('late', 'end'))
    end

    def asked
      engine(menu_flow).tap(&:start)
    end

    it 'waits for the answer, for up to 23 hours' do
      walk = engine(menu_flow)
      expect(walk.start).to have_attributes(kind: :waiting, wake_at: world.now + 23.hours)
      expect(walk.state).to include('block' => 'menu', 'phase' => 'asked', 'asked' => 1)
      expect(world.said).to eq([['Escolha', %w[Vendas Suporte]]])
    end

    it 'follows the option the customer picked' do
      expect(engine(menu_flow, asked.state).reply(said('1')).kind).to eq(:to_ai)
      expect(engine(menu_flow, asked.state).reply(said('suporte')).kind).to eq(:default)
    end

    it 'asks again when it does not understand and takes the other way after 3 tries' do
      state = asked.state
      2.times do
        walk = engine(menu_flow, state)
        expect(walk.reply(said('hã?')).kind).to eq(:waiting)
        state = walk.state
      end

      expect(world.said.last(2)).to eq([['Não entendi.', %w[Vendas Suporte]]] * 2)
      expect(engine(menu_flow, state).reply(said('hã?'))).to have_attributes(kind: :to_human, team_id: 3)
    end

    it 'does not count what was written before the question arrived' do
      walk = engine(menu_flow, asked.state)
      expect(walk.reply(said('bom dia', early: true))).to have_attributes(kind: :waiting, wake_at: world.now + 23.hours)
      expect(world.said.size).to eq(1)
      expect(walk.state['attempts']).to be_nil
    end

    it 'asks again when the question never reached the customer' do
      state = asked.state
      world.lost = true
      expect(engine(menu_flow, state).reply(said('1')).kind).to eq(:waiting)
      expect(world.said).to eq([['Escolha', %w[Vendas Suporte]]] * 2)
    end

    it 'takes the way of who did not answer, or just ends without one' do
      expect(engine(menu_flow, asked.state).wake.kind).to eq(:completed)

      without_exit = flow(menu)
      walk = engine(without_exit).tap(&:start)
      expect(engine(without_exit, walk.state).wake.kind).to eq(:no_reply)
    end

    it 'goes to another chatbot when the customer writes its keyword' do
      state = asked.state
      world.other = 7
      world.flows[7] = flow(block('x', 'message', text: 'Horários'), block('y', 'end'))

      expect(engine(menu_flow, state).reply(said('horário')).kind).to eq(:default)
      expect(world.said.last).to eq('Horários')
    end
  end

  describe 'a question' do
    let(:question_flow) do
      flow(block('q', 'question', text: 'Seu e-mail?', answer_type: 'email', save_to: 'contact.email', max_attempts: 1,
                                  next: 'ok', failed_next: 'no'),
           block('ok', 'end', text: 'Anotado'), block('no', 'team'))
    end

    it 'saves the answer and goes on' do
      walk = engine(question_flow).tap(&:start)
      expect(engine(question_flow, walk.state).reply(said('é ana@exemplo.com')).kind).to eq(:completed)
      expect(world.saved).to eq('contact.email' => 'ana@exemplo.com')
    end

    it 'respects the number of tries of the block' do
      walk = engine(question_flow).tap(&:start)
      expect(engine(question_flow, walk.state).reply(said('não tenho')).kind).to eq(:to_human)
      expect(world.saved).to be_empty
    end
  end

  describe 'a pause' do
    def paused(**details)
      pause_flow = flow(block('w', 'wait', next: 'a', **details), block('a', 'end', text: 'Oi de novo'), block('r', 'team'))
      walk = engine(pause_flow)
      [pause_flow, walk, walk.start]
    end

    it 'goes on when the time is over' do
      pause_flow, walk, result = paused(amount: 2, unit: 'hours')
      expect(result.wake_at).to eq(world.now + 2.hours)
      expect(engine(pause_flow, walk.state).wake.kind).to eq(:completed)
      expect(world.said).to eq(['Oi de novo'])
    end

    it 'keeps a short pause, and stops a long one, when the customer writes' do
      pause_flow, walk, result = paused(amount: 30, unit: 'seconds')
      expect(engine(pause_flow, walk.state).reply(said('oi'))).to have_attributes(kind: :waiting, wake_at: result.wake_at)

      pause_flow, walk, = paused(amount: 2, unit: 'hours')
      expect(engine(pause_flow, walk.state).reply(said('oi')).kind).to eq(:default)

      pause_flow, walk, = paused(amount: 30, unit: 'seconds', reply_next: 'r')
      expect(engine(pause_flow, walk.state).reply(said('oi')).kind).to eq(:to_human)
    end
  end

  it 'takes the way of the condition' do
    rules = [{ 'type' => 'label', 'label' => 'vip' }, { 'type' => 'label', 'label' => 'novo' }]
    world.met = %w[vip]
    ways = { next: 'yes', else_next: 'no' }
    blocks = [block('yes', 'ai'), block('no', 'end')]

    expect(engine(flow(block('c', 'condition', match: 'any', rules: rules, **ways), *blocks)).start.kind).to eq(:to_ai)
    expect(engine(flow(block('c', 'condition', match: 'all', rules: rules, **ways), *blocks)).start.kind).to eq(:completed)
  end

  it 'does the actions in order' do
    actions = [{ 'type' => 'add_label' }, { 'type' => 'move_stage' }]
    engine(flow(block('a', 'action', actions: actions))).start
    expect(world.acted).to eq(%w[add_label move_stage])
  end

  it 'goes on in another chatbot, or passes the conversation on when it is not live' do
    world.flows[7] = flow(block('x', 'end', text: 'Outro'))
    expect(engine(flow(block('a', 'chatbot', chatbot_id: 7))).start.kind).to eq(:completed)
    expect(engine(flow(block('a', 'chatbot', chatbot_id: 8))).start.kind).to eq(:default)
  end

  it 'holds the message while the WhatsApp window is closed and sends it when the customer writes' do
    held_flow = flow(block('a', 'message', text: 'Oi', next: 'b'), block('b', 'end'))
    world.closed = true
    walk = engine(held_flow)
    expect(walk.start).to have_attributes(kind: :waiting, wake_at: nil)

    world.closed = false
    expect(engine(held_flow, walk.state).reply(said('olá')).kind).to eq(:completed)
    expect(world.said).to eq(['Oi'])
  end

  it 'gives up when nothing can be sent, but still passes the conversation on' do
    world.blocked = true
    expect(engine(flow(block('a', 'message', text: 'Oi'))).start).to have_attributes(kind: :failed, reason: 'cannot_send')
    expect(engine(flow(block('a', 'team', text: 'Um momento', user_id: 5))).start).to have_attributes(kind: :to_human, user_id: 5)
  end
end
