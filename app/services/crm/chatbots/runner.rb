# Moves one conversation through its chatbot. Every pass holds the run's row
# lock and is one transaction: two workers never move the same run, and when
# something raises nothing of that pass is kept, so a job can safely run again.
class Crm::Chatbots::Runner
  # A shorter pause has its own job; the others wait for the minute's TickJob.
  OWN_JOB = 10.minutes
  # After the last words are queued, how long between looks at the queue.
  CLOSING_CHECK = 5.seconds

  attr_reader :run

  # Starts a chatbot on a conversation. Returns the run, or nil when another
  # one is already there. `message` is the customer message that started it.
  def self.start(chatbot:, conversation:, message:)
    Crm::Chatbots::InstagramFollow.new(conversation).refresh(chatbot.published_version.flow)
    run = CrmChatbotRun.new(account_id: conversation.account_id, chatbot: chatbot, version: chatbot.published_version,
                            conversation: conversation, last_message_id: message.id)
    CrmChatbotRun.transaction(requires_new: true) do
      run.save!
      new(run).start!
    end
    run
  rescue ActiveRecord::RecordNotUnique
    nil
  end

  def initialize(run)
    @run = run
  end

  def start!
    pass(&:start)
  end

  # The customer wrote: reads everything that arrived up to this message.
  def reply!(message)
    refresh_follow
    pass do |engine|
      messages = unread(message)
      next if messages.empty?

      @run.last_message_id = messages.last.id
      next pass_on if closing?
      # Only a mention in a story: it answers nothing.
      next if messages.all? { |item| Crm::Chatbots.story_trigger(item) == 'story_mention' }

      engine.reply(reading(messages))
    end
  end

  # The customer picked an option on the message itself (website chat).
  def choose!(outbound_id, title)
    pass do |engine|
      next unless @run.state['phase'] == 'asked' && @run.state['asked'] == outbound_id

      engine.reply(Crm::Chatbots::Engine::Reply.new(texts: [title], early: false))
    end
  end

  # The pause or the time to answer is over. Harmless when it is not.
  def wake!
    refresh_follow
    pass do |engine|
      next if @run.wake_at.nil? || @run.wake_at > now
      next close if closing?

      engine.wake
    end
  end

  # Somebody took the conversation, or the chatbot left it.
  def cancel!(reason)
    @run.with_lock do
      next unless @run.active?

      finish(:cancelled, reason)
      Crm::Outbound.cancel(source_type: Crm::Chatbots::OUTBOUND_SOURCE, source_id: @run.id)
    end
  end

  # Something broke: the team goes on from here.
  def fail!(reason)
    locked { hand_to_team(:failed, reason) }
  end

  private

  def conversation
    @run.conversation
  end

  # Asks Instagram before the lock, so no other job waits for the answer.
  def refresh_follow
    Crm::Chatbots::InstagramFollow.new(conversation).refresh(@run.version.flow)
  end

  def now
    @now ||= Time.current
  end

  def closing?
    @run.state['phase'] == 'closing'
  end

  # Yields the engine; its result (nil: nothing to do) decides what comes next.
  def pass
    locked do
      next finish(:cancelled, 'human_took_over') if conversation.assignee_id.present? || !conversation.pending?

      engine = Crm::Chatbots::Engine.new(flow: Crm::Chatbots::Flow.new(@run.version.flow), state: @run.state,
                                         world: Crm::Chatbots::LiveWorld.new(@run, now: now))
      result = yield(engine)
      settle(result, engine.state) if result.is_a?(Crm::Chatbots::Engine::Result)
    end
  end

  # What a pass changes is done "by the chatbot" (Current.executed_by).
  # The inbox brakes are locked before the conversation changes, in the same
  # order as the delivery of the messages, so the two never block each other.
  def locked
    previous = Current.executed_by
    Current.executed_by = @run.chatbot
    @run.with_lock do
      next unless @run.active?

      CrmSendGuard.lock.find_by(inbox_id: conversation.inbox_id)
      yield
    end
  ensure
    Current.executed_by = previous
  end

  def unread(message)
    conversation.messages.incoming.where(private: false, id: (@run.last_message_id.to_i + 1)..message.id).order(:id).to_a
  end

  def reading(messages)
    Crm::Chatbots::Engine::Reply.new(texts: messages.filter_map { |message| Crm::Chatbots.words_of(message) },
                                     early: early?(messages.last))
  end

  # Written before the question could be read: it does not count as a wrong answer.
  def early?(message)
    row = CrmOutboundMessage.find_by(id: @run.state['asked'])
    row.present? && (row.queued? || (row.sent? && message.created_at < row.sent_at + 3.seconds))
  end

  def settle(result, state)
    @run.state = state
    case result.kind
    when :waiting then wait_until(result.wake_at)
    when :default, :to_ai then pass_on
    when :to_human then hand_to_team(:to_human, 'team', team_id: result.team_id, user_id: result.user_id)
    when :completed then close
    when :no_reply then finish(:completed, 'no_reply')
    else hand_to_team(:failed, result.reason)
    end
  end

  def wait_until(time)
    @run.update!(wake_at: time)
    Crm::Chatbots::WakeJob.set(wait_until: time).perform_later(@run.id) if time && time <= now + OWN_JOB
  end

  def finish(status, reason)
    @run.update!(status: status, end_reason: reason, ended_at: now, wake_at: nil, ai_in_charge: status == :to_ai)
  end

  # To the AI agents of the inbox or, when none of them answers, to the team.
  def pass_on
    ai_available? ? hand_to_ai : hand_to_team(:to_human, 'flow_ended')
  end

  def ai_available?
    AccountModules.enabled?(@run.account, 'ai_agents') && Crm::AiAgents.active_for_inbox?(conversation.inbox) &&
      !CrmAiHandoff.paused_for?(conversation) && !Crm::AiAgents.contact_ai_blocked?(conversation)
  end

  # The AI agents answer the customer's last message and go on from there.
  def hand_to_ai
    finish(:to_ai, 'ai')
    Crm::AiAgents::MessageJob.perform_later(@run.last_message_id)
  end

  def hand_to_team(status, reason, team_id: nil, user_id: nil)
    finish(status, reason)
    assign(team_id, user_id)
    Crm::Chatbots::TeamHandoff.call(conversation, chatbot: @run.chatbot)
  end

  # One at a time: together, a person who is not in the team would be left out.
  def assign(team_id, user_id)
    team = Team.find_by(id: team_id, account_id: @run.account_id) if team_id
    agent = conversation.inbox.assignable_agents.find { |user| user.id == user_id } if user_id
    conversation.update!(team: team) if team
    conversation.update!(assignee: agent) if agent
  end

  # The conversation is resolved only after the last words went out.
  def close
    if CrmOutboundMessage.queued.exists?(source_type: Crm::Chatbots::OUTBOUND_SOURCE, source_id: @run.id)
      @run.state = @run.state.merge('phase' => 'closing')
      return wait_until(now + CLOSING_CHECK)
    end

    finish(:completed, 'flow_finished')
    conversation.resolved!
  end
end
