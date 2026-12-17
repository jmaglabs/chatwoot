# WebRTC signaling of a conversation video call. The two browsers exchange SDP and ICE candidates
# here; audio and video go straight between them.
#
# Who can subscribe:
#   contact (guest): { token } of an open room (public link, no login)
#   agent:           { call_id, user_id, pubsub_token } of a user who can see the conversation
# Messages: perform('signal', { kind, payload }) is relayed to the room as { from, kind, payload }.
# The server also sends { from: 'server', kind: 'ended' | 'guest_joined' }.
class VideoCallChannel < ApplicationCable::Channel
  SIGNAL_KINDS = %w[hello offer answer ice bye media].freeze
  MAX_PAYLOAD_BYTES = 16_384
  MAX_SIGNALS_PER_MINUTE = 300

  def self.stream_name(call)
    "conversation_video_call_#{call.id}"
  end

  def subscribed
    @call, @role = find_room
    return reject if @call.blank?

    stream_from self.class.stream_name(@call)
    guest_joined if @role == 'guest'
  end

  def unsubscribed
    return if @call.blank?

    relay('bye', nil)
  end

  def signal(data)
    kind = data['kind'].to_s
    return unless SIGNAL_KINDS.include?(kind)
    return if data['payload'].to_json.bytesize > MAX_PAYLOAD_BYTES
    return if throttled? || !room_open?

    relay(kind, data['payload'])
  end

  private

  def relay(kind, payload)
    ActionCable.server.broadcast(self.class.stream_name(@call), { from: @role, kind: kind, payload: payload })
  end

  def find_room
    return [ConversationVideoCall.find_usable_by_token(params[:token]), 'guest'] if params[:token].present?

    call = ConversationVideoCall.open_now.find_by(id: params[:call_id])
    return [nil, nil] if call.blank? || !agent_allowed?(call)

    [call, 'agent']
  end

  def agent_allowed?(call)
    user = User.find_by(id: params[:user_id], pubsub_token: params[:pubsub_token].to_s)
    return false if user.blank? || params[:pubsub_token].blank?

    account_user = AccountUser.find_by(account_id: call.account_id, user_id: user.id)
    return false if account_user.blank?

    ConversationPolicy.new({ user: user, account: call.account, account_user: account_user }, call.conversation).show?
  end

  def guest_joined
    @call.guest_joined!
    ActionCable.server.broadcast(self.class.stream_name(@call), { from: 'server', kind: 'guest_joined' })
  end

  # The room can end while the browsers are still connected: stop relaying right away.
  def room_open?
    status, expires_at = ConversationVideoCall.where(id: @call.id).pick(:status, :expires_at)
    status == 'live' && expires_at&.future?
  end

  def throttled?
    minute = Time.current.to_i / 60
    if @minute != minute
      @minute = minute
      @signals = 0
    end
    @signals += 1
    @signals > MAX_SIGNALS_PER_MINUTE
  end
end
