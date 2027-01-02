# Who of the team has a conversation open right now, so the others see
# "Ana também está vendo". The dashboard tells it over ActionCable
# (RoomChannel#viewing) when a conversation opens or closes, and again every
# presence beat (about 20 s) while it stays open. A viewer that stopped beating
# for EXPIRES_IN is gone (closed tab, lost connection).
#
# The list goes to Conversations::Audience only when it changes;
# the one who just opened it also gets the current list and what the AI is doing
# (Crm::AiAgents::Activity).
class Conversations::ViewerTracker
  EVENT = 'conversation.viewers'.freeze
  EXPIRES_IN = 60.seconds
  MAX_VIEWERS = 10
  VIEWERS_KEY = 'conversation_viewers:%<conversation_id>d'.freeze
  VIEWING_KEY = 'conversation_viewing:%<account_id>d:%<user_id>d'.freeze

  def initialize(account, user, pubsub_token: nil)
    @account = account
    @user = user
    @pubsub_token = pubsub_token
  end

  # display_id: the conversation open now, or nil when none. initial: the
  # dashboard has just opened it and wants the current list back.
  def view(display_id, initial: false)
    conversation = display_id.present? ? allowed_conversation(display_id) : nil
    leave_previous(conversation)
    return Redis::Alfred.delete(viewing_key) if conversation.nil?

    if mark_viewing(conversation)
      broadcast(conversation)
    elsif initial
      Conversations::LiveStatus.broadcast([@pubsub_token].compact, EVENT, payload(conversation))
    end
  end

  # The cable connection closed.
  def leave
    previous_id = Redis::Alfred.get(viewing_key).to_i
    Redis::Alfred.delete(viewing_key)
    leave_conversation(previous_id) if previous_id.positive?
  end

  def self.viewer_ids(conversation)
    key = format(VIEWERS_KEY, conversation_id: conversation.id)
    Redis::Alfred.zrangebyscore(key, (Time.current - EXPIRES_IN).to_i, '+inf').map(&:to_i)
  end

  private

  def leave_previous(conversation)
    previous_id = Redis::Alfred.get(viewing_key).to_i
    leave_conversation(previous_id) if previous_id.positive? && previous_id != conversation&.id
  end

  # Marks this user on the conversation; true when the list changed (joined,
  # or someone else timed out).
  def mark_viewing(conversation)
    key = viewers_key(conversation.id)
    Redis::Alfred.setex(viewing_key, conversation.id, EXPIRES_IN.to_i)
    joined = Redis::Alfred.zscore(key, @user.id).nil?
    Redis::Alfred.zadd(key, Time.current.to_i, @user.id)
    Redis::Alfred.expire(key, EXPIRES_IN.to_i * 2)
    pruned = prune(conversation.id)
    joined || pruned
  end

  def leave_conversation(conversation_id)
    removed = Redis::Alfred.with { |redis| redis.zrem(viewers_key(conversation_id), @user.id) }
    conversation = @account.conversations.find_by(id: conversation_id)
    broadcast(conversation) if conversation && removed
  end

  def prune(conversation_id)
    Redis::Alfred.zremrangebyscore(viewers_key(conversation_id), '-inf', "(#{(Time.current - EXPIRES_IN).to_i}").to_i.positive?
  end

  # Only someone who can see the conversation: an administrator or a member of its inbox whose role opens it,
  # with the Chat system (AccountSystems).
  def allowed_conversation(display_id)
    conversation = @account.conversations.find_by(display_id: display_id.to_i)
    return if conversation.nil? || account_user.nil? || !account_user.system?(AccountSystems::CHAT)
    return conversation if account_user.administrator?

    conversation if conversation.inbox.members.exists?(id: @user.id) && Conversations::RoleScope.new(account_user).allows?(conversation)
  end

  def account_user
    @account_user ||= @user.account_users.find_by(account_id: @account.id)
  end

  def broadcast(conversation)
    Conversations::LiveStatus.broadcast(Conversations::LiveStatus.tokens(conversation), EVENT, payload(conversation))
  end

  def payload(conversation)
    ids = self.class.viewer_ids(conversation).first(MAX_VIEWERS)
    viewers = @account.users.where(id: ids).map { |user| user.push_event_data.slice(:id, :name, :available_name, :thumbnail) }
    { account_id: @account.id, conversation_id: conversation.display_id, viewers: viewers,
      ai_activity: Crm::AiAgents::Activity.current(conversation) }
  end

  def viewers_key(conversation_id)
    format(VIEWERS_KEY, conversation_id: conversation_id)
  end

  def viewing_key
    format(VIEWING_KEY, account_id: @account.id, user_id: @user.id)
  end
end
