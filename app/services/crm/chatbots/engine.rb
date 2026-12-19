# Walks a flow: says, asks, checks and acts until it has to wait for the
# customer or for the time, or until the conversation leaves the chatbot.
#
# It keeps its place in `state` (block, phase, attempts...) and does everything
# through `world` (Crm::Chatbots::LiveWorld), which sends the messages and
# changes the conversation.
#
# It never runs away: a pass has a step limit, and so has what the chatbot does
# without the customer writing. Over a limit the conversation goes to the team.
class Crm::Chatbots::Engine
  MAX_STEPS = 50
  # Messages and pauses in a row without an answer of the customer.
  MAX_UNANSWERED = 30

  # The message cannot go out now, but can when the customer writes again.
  class OnHold < StandardError; end
  # Nothing can be sent to this customer.
  class CannotSend < StandardError; end

  # kind: waiting, default (the AI agents or the team), to_ai, to_human,
  # completed, no_reply or failed.
  Result = Struct.new(:kind, :wake_at, :reason, :team_id, :user_id, keyword_init: true)
  # texts: what the customer wrote since the last time, oldest first.
  # early: sent before the question reached the customer.
  Reply = Struct.new(:texts, :early, keyword_init: true)

  attr_reader :state

  def initialize(flow:, state:, world:)
    @flow = flow
    @state = state.deep_dup
    @world = world
  end

  def start
    guarded { walk(@flow.start) }
  end

  # The customer wrote.
  def reply(reply)
    guarded do
      @state['unanswered'] = 0
      case @state['phase']
      when 'asked' then answer(current, reply)
      when 'paused' then interrupt(current)
      when 'held' then walk(current['id'])
      end
    end
  end

  # The pause, or the time to answer, is over.
  def wake
    guarded do
      case @state['phase']
      when 'asked' then current['timeout_next'].present? ? walk(current['timeout_next']) : result(:no_reply)
      when 'paused' then walk(current['next'])
      else keep_waiting
      end
    end
  end

  private

  def guarded
    yield
  rescue OnHold
    wait_for_customer('held', nil)
  rescue CannotSend
    result(:failed, reason: 'cannot_send')
  end

  def current
    @flow.block(@state['block'])
  end

  def walk(id)
    MAX_STEPS.times do
      return result(:default) if id.blank?

      block = @flow.block(id)
      return result(:failed, reason: 'block_missing') if block.nil?
      return result(:failed, reason: 'too_many_messages') if @state['unanswered'].to_i >= MAX_UNANSWERED

      @state = @state.slice('unanswered').merge('block' => id)
      outcome = send(:"run_#{block['type']}", block)
      return outcome if outcome.is_a?(Result)

      id = outcome
    end
    result(:failed, reason: 'too_many_steps')
  end

  def result(kind, **details)
    @state = @state.slice('block')
    Result.new(kind: kind, **details)
  end

  def wait_for_customer(phase, wake_at)
    @state['phase'] = phase
    @state['wake_at'] = wake_at&.iso8601
    Result.new(kind: :waiting, wake_at: wake_at)
  end

  # Nothing changes: the same pause, until the same time.
  def keep_waiting
    wake_at = @state['wake_at'].presence && Time.zone.parse(@state['wake_at'])
    Result.new(kind: :waiting, wake_at: wake_at)
  end

  # extra: media and template of a message block (see Crm::Chatbots::MessageValidation).
  def say(text, options: nil, **extra)
    @state['unanswered'] = @state['unanswered'].to_i + 1
    @world.say(text, options: options, **extra)
  end

  # The last words before the conversation leaves the chatbot: it leaves anyway.
  def say_goodbye(text)
    say(text) if text.present?
  rescue OnHold, CannotSend
    nil
  end

  # --- blocks ---

  def run_message(block)
    say(block['text'], media: block['media'], template: block['whatsapp_template'])
    block['next']
  end

  def run_menu(block)
    ask(block, block['text'])
  end

  def run_question(block)
    ask(block, block['text'])
  end

  def run_condition(block)
    results = block['rules'].lazy.map { |rule| @world.rule?(rule) }
    met = block['match'] == 'any' ? results.any? : results.all?
    met ? block['next'] : block['else_next']
  end

  def run_action(block)
    block['actions'].each { |action| @world.act(action) }
    block['next']
  end

  def run_wait(block)
    @state['unanswered'] = @state['unanswered'].to_i + 1
    wait_for_customer('paused', @world.now + Crm::Chatbots::Flow.wait_duration(block))
  end

  def run_chatbot(block)
    switch_to(block['chatbot_id'])
  end

  def run_ai(block)
    say_goodbye(block['text'])
    result(:to_ai)
  end

  def run_team(block)
    say_goodbye(block['text'])
    result(:to_human, team_id: block['team_id'], user_id: block['user_id'])
  end

  def run_end(block)
    say_goodbye(block['text'])
    result(:completed)
  end

  # --- questions and answers ---

  def ask(block, text)
    @state['asked'] = say(text, options: menu_titles(block))
    wait_for_customer('asked', @world.now + (block['timeout_minutes'] || Crm::Chatbots::Flow::DEFAULT_TIMEOUT_MINUTES).minutes)
  end

  def menu_titles(block)
    block['options']&.pluck('title')
  end

  def answer(block, reply)
    # The question never reached the customer.
    return walk(block['id']) unless @world.reached?(@state['asked'])

    option = block['type'] == 'menu' && Crm::Chatbots::Choices.pick(block['options'], reply.texts)
    return walk(option['next']) if option

    value = block['type'] == 'question' ? Crm::Chatbots::Answer.read(block['answer_type'], reply.texts, account: @world.account) : nil
    return not_understood(block, reply) if value.nil?

    @world.save_field(block['save_to'], value) if block['save_to'].present?
    walk(block['next'])
  end

  def not_understood(block, reply)
    return keep_waiting if reply.early

    other = @world.chatbot_for(reply.texts)
    return walk(switch_to(other)) if other

    attempts = @state['attempts'].to_i + 1
    return walk(block['failed_next']) if attempts >= (block['max_attempts'] || Crm::Chatbots::Flow::DEFAULT_ATTEMPTS)

    asked = ask(block, block['error_text'].presence || @world.default_error(block))
    @state['attempts'] = attempts
    asked
  end

  # The customer wrote during a pause.
  def interrupt(block)
    return walk(block['reply_next']) if block['reply_next'].present?

    Crm::Chatbots::Flow.wait_duration(block) > Crm::Chatbots::Flow::SHORT_WAIT ? result(:default) : keep_waiting
  end

  # Goes on in another chatbot. Returns its first block (nil: it is not live).
  def switch_to(chatbot_id)
    flow = @world.open_chatbot(chatbot_id)
    return if flow.nil?

    @flow = flow
    flow.start
  end
end
