# Plays the "Menu de atendimento" (TwilioVoiceMenu) of a received call and follows the key the customer pressed.
#
#   entry = TwilioVoice::MenuFlow.entry(channel)          # nil: no menu, the call goes on as before
#   twiml = TwilioVoice::MenuFlow.new(call).start(entry)   # first greeting (or the after-hours message)
#   twiml = TwilioVoice::MenuFlow.new(call).answer(step: 1, menu_id: 3, digits: '2')  # <Gather action>
#
# While the customer chooses, the call is in_progress with no agent and details['menu']['state'] = 'choosing'.
# A key that rings people moves it to `ringing` (the usual queue, RingTimeoutJob and the missed-call notice);
# a key for the AI hands it to "Atendimento por voz com IA" like a call without menu.
#
# Never a dead end: a team, person or menu deleted, nobody of the team with the inbox, the AI not ready or too many
# steps (submenus in a circle) ring every agent of the inbox instead, with the reason in details['menu'].
# Twilio retries a <Gather action> it got no answer for: each step is answered once and a retry gets the same TwiML,
# so nothing rings or changes twice.
class TwilioVoice::MenuFlow
  MAX_STEPS = 15

  # store: false for an answer that only repeats or refuses, so the TwiML of the step stays the one to replay.
  Result = Struct.new(:twiml, :after, :store, keyword_init: true)

  def self.entry(channel)
    settings = channel.menu
    return unless settings.enabled?

    menus = TwilioVoiceMenu.where(account_id: channel.account_id)
    if channel.inbox.out_of_office?
      return { message: settings.after_hours_message } if settings.after_hours == 'message'

      after_hours_menu = settings.after_hours == 'menu' && menus.find_by(id: settings.after_hours_menu_id)
      return { menu: after_hours_menu } if after_hours_menu
    end
    menu = menus.find_by(id: settings.menu_id)
    { menu: menu } if menu
  end

  def initialize(call)
    @call = call
  end

  def start(entry)
    locked { entry[:menu] ? gather(entry[:menu]) : after_hours(entry[:message]) }
  end

  def answer(step:, menu_id:, digits:)
    step = step.to_i
    locked do
      if step.positive? && step <= state['answered_step'].to_i
        Result.new(twiml: current_twiml, store: false)
      elsif !@call.live? || state['state'] != 'choosing' || step != state['step'].to_i
        Result.new(twiml: stale_twiml, store: false)
      else
        save_state('answered_step' => step)
        choose(menu_id, digits.to_s.first(1))
      end
    end
  end

  # The TwiML of the step the customer is in, for a retried incoming webhook.
  def current_twiml
    state['last_twiml'] || TwilioVoice::Twiml.hangup
  end

  private

  def state
    @call.details['menu'].to_h
  end

  def save_state(values)
    @call.details = @call.details.merge('menu' => state.merge(values))
  end

  # The state and the TwiML are saved under the row lock; pushes, jobs and the team change come after it.
  def locked
    result = @call.with_lock do
      outcome = yield
      unless outcome.store == false
        save_state('last_twiml' => outcome.twiml)
        @call.save!
      end
      outcome
    end
    result.after&.call
    result.twiml
  end

  def stale_twiml
    return TwilioVoice::Twiml.hangup unless @call.live?

    @call.ringing? ? TwilioVoice::Twiml.customer_waits(@call) : current_twiml
  end

  def account
    @call.account
  end

  def menus
    TwilioVoiceMenu.where(account_id: @call.account_id)
  end

  def choose(menu_id, digit)
    menu = menus.find_by(id: menu_id)
    return ring(nil, reason: 'menu_missing') if menu.nil?

    option = menu.option_for(digit) if digit.present?
    return retry_or_fallback(menu, digit.blank? ? 'no_input' : 'invalid') if option.nil?

    save_state('choices' => state['choices'].to_a + [{ 'digit' => digit, 'label' => option['label'], 'menu_id' => menu.id }])
    apply(option, menu)
  end

  def retry_or_fallback(menu, reason)
    attempts = state['attempts'].to_i + 1
    return gather(menu, attempts: attempts, prefix: reason) if attempts < menu.max_attempts

    save_state('fallback_reason' => reason)
    apply(menu.fallback, menu)
  end

  def apply(step, menu)
    case step['action']
    when 'repeat' then gather(menu)
    when 'menu' then open_menu(step['target_id'])
    when 'message' then say_and_end(step['message'])
    when 'team' then ring_team(step['target_id'])
    when 'agent' then ring_agent(step['target_id'])
    when 'ai' then hand_to_ai
    else ring(nil)
    end
  end

  def open_menu(menu_id)
    menu = menus.find_by(id: menu_id)
    menu ? gather(menu) : ring(nil, reason: 'menu_missing')
  end

  def gather(menu, attempts: 0, prefix: nil)
    step = state['step'].to_i + 1
    return ring(nil, reason: 'too_many_steps') if step > MAX_STEPS

    save_state('state' => 'choosing', 'menu_id' => menu.id, 'menu_name' => menu.name, 'step' => step, 'attempts' => attempts,
               'started_at' => state['started_at'] || Time.current.to_i)
    Result.new(twiml: TwilioVoice::Twiml.menu(@call, menu, step: step, prefix: prefix && phrase(prefix)))
  end

  def phrase(key)
    I18n.with_locale(locale) { I18n.t("twilio_voice_calls.menu.#{key}") }
  end

  def locale
    TwilioVoice::Notifier.new(@call).locale
  end

  # Outside the working hours: the message, then the call ends as missed so the team sees it and calls back.
  def after_hours(message)
    save_state('state' => 'ended', 'outcome' => 'after_hours', 'started_at' => Time.current.to_i)
    Result.new(twiml: TwilioVoice::Twiml.say_and_hangup(message, locale))
  end

  # A key that only informs ("our address is…"): the menu answered the call.
  def say_and_end(message)
    save_state('state' => 'ended', 'outcome' => 'message')
    @call.answered_at ||= Time.current
    Result.new(twiml: TwilioVoice::Twiml.say_and_hangup(message, locale), after: notify_updated)
  end

  def ring_team(team_id)
    team = account.teams.find_by(id: team_id)
    return ring(nil, reason: 'team_missing') if team.nil?

    ids = reachable(team.members.pluck(:id))
    ring(ids.presence, reason: ids.empty? ? 'team_unreachable' : nil, team: team)
  end

  def ring_agent(user_id)
    ids = reachable([user_id.to_i])
    ring(ids.presence, reason: ids.empty? ? 'agent_unreachable' : nil)
  end

  # Only who can open the call: the inbox members its role lets in, and the administrators.
  def reachable(user_ids)
    return [] if user_ids.blank? || @call.conversation.nil?

    members = Conversations::Audience.new(@call.conversation).members.where(id: user_ids).pluck(:id)
    (members + account.administrators.where(id: user_ids).pluck(:id)).uniq
  end

  # user_ids nil rings every agent of the inbox, like a call without menu.
  def ring(user_ids, reason: nil, team: nil)
    save_state('state' => 'routed', 'routed_at' => Time.current.to_i, 'ring_user_ids' => user_ids,
               'team_id' => team&.id, 'fallback_reason' => reason || state['fallback_reason'])
    @call.status = 'ringing'
    after = lambda do
      @call.conversation.update!(team: team) if team && @call.conversation && @call.conversation.team_id != team.id
      TwilioVoice::Notifier.new(@call).ringing!
      TwilioVoice::RingTimeoutJob.set(wait: @call.channel.ring_seconds.seconds).perform_later(@call.id)
    end
    Result.new(twiml: TwilioVoice::Twiml.customer_waits(@call), after: after)
  end

  def hand_to_ai
    # Only people talk to a contact with the AI blocked (CrmContactAiBlock): the key of the AI rings the team.
    return ring(nil, reason: CrmContactAiBlock::CODE) if CrmContactAiBlock.blocked?(@call.contact_id)

    setup = TwilioVoice::Ai::Setup.new(channel: @call.channel, conversation: @call.conversation)
    unless setup.settings.enabled? && setup.problem.nil?
      Rails.logger.info("[TWILIO_VOICE_MENU] AI not ready call_id=#{@call.id} code=#{setup.problem || 'off'}")
      return ring(nil, reason: 'ai_unavailable')
    end

    save_state('state' => 'routed', 'routed_at' => Time.current.to_i, 'routed_to' => 'ai')
    start_ai(setup.agent)
    Result.new(twiml: TwilioVoice::Twiml.ai_stream(@call, TwilioVoice::Ai::StreamToken.issue(@call)), after: notify_updated)
  end

  # The same details as a call the AI answers without menu (TwilioVoice::Inbound#answer_with_ai).
  def start_ai(agent)
    @call.details = @call.details.merge('ai' => { 'state' => 'answering', 'agent_id' => agent.id, 'agent_name' => agent.name,
                                                  'started_at' => Time.current.to_i })
  end

  def notify_updated
    -> { TwilioVoice::Notifier.new(@call).updated! }
  end
end
