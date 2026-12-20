# Tells the people with the conversation open what the AI agent is doing while
# it answers (Crm::AiAgents::Responder): reading the conversation, using a tool
# of another system, or writing the answer. Only a notice for the team: it never
# changes what the AI does, and it never reaches the customer.
#
#   activity = Crm::AiAgents::Activity.new(conversation, agent)
#   activity.reading!
#   activity.tool!('Pedidos')   # while the tool runs
#   activity.typing!            # while the model writes
#   activity.typing_until!(time) # bubbles still queued to go out
#   activity.done!              # answer sent, handed off or failed
#
# The state also stays in Redis for EXPIRES_IN, so someone who opens the
# conversation in the middle sees it (Conversations::ViewerTracker sends it), and
# the dashboard hides it by itself at expires_at when the job died.
class Crm::AiAgents::Activity
  EVENT = 'conversation.ai_activity'.freeze
  EXPIRES_IN = 60.seconds
  STATES = %w[reading tool typing].freeze
  KEY = 'crm_ai_activity:%<conversation_id>d'.freeze

  def self.current(conversation)
    raw = Redis::Alfred.get(format(KEY, conversation_id: conversation.id))
    data = raw.present? ? JSON.parse(raw) : nil
    data if data && data['expires_at'].to_i > Time.current.to_i
  rescue StandardError
    nil
  end

  def initialize(conversation, agent)
    @conversation = conversation
    @agent = agent
  end

  attr_writer :agent

  def reading!
    publish('reading')
  end

  def typing!
    publish('typing')
  end

  def tool!(label)
    publish('tool', tool: label.to_s.first(60))
  end

  # The answer is queued and its last bubble goes out at `time` (Crm::Outbound
  # delays): the notice keeps "typing" until then, never longer than EXPIRES_IN.
  def typing_until!(time)
    return if time.nil? || time <= Time.current

    @lingering = true
    publish('typing', expires_at: [time + 3.seconds, EXPIRES_IN.from_now].min)
  end

  def done!
    return if @lingering || !@published

    safely do
      Redis::Alfred.delete(key)
      Conversations::LiveStatus.broadcast(tokens, EVENT, payload(nil))
    end
  end

  private

  def publish(state, tool: nil, expires_at: EXPIRES_IN.from_now)
    @published = true
    safely do
      data = payload({ state: state, tool: tool, agent_name: @agent&.name, expires_at: expires_at.to_i }.compact)
      Redis::Alfred.setex(key, data[:activity].to_json, (expires_at - Time.current).ceil.clamp(1, EXPIRES_IN.to_i))
      Conversations::LiveStatus.broadcast(tokens, EVENT, data)
    end
  end

  def payload(activity)
    { account_id: @conversation.account_id, conversation_id: @conversation.display_id, activity: activity }
  end

  def tokens
    @tokens ||= Conversations::LiveStatus.tokens(@conversation)
  end

  def key
    format(KEY, conversation_id: @conversation.id)
  end

  def safely
    yield
  rescue StandardError => e
    Rails.logger.warn("[CRM AI activity] #{e.class}")
  end
end
