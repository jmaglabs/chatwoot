# == Schema Information
#
# Table name: conversation_video_calls
#
#  id              :bigint           not null, primary key
#  end_reason      :string(20)
#  ended_at        :datetime
#  expires_at      :datetime         not null
#  guest_joined_at :datetime
#  link_sent       :boolean          default(FALSE), not null
#  status          :integer          default("live"), not null
#  token           :string(64)       not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  conversation_id :bigint           not null
#  created_by_id   :bigint
#  display_id      :integer
#  ended_by_id     :bigint
#  message_id      :bigint
#
# Indexes
#
#  index_conversation_video_calls_on_account_id_and_created_at   (account_id,created_at)
#  index_conversation_video_calls_on_account_id_and_display_id   (account_id,display_id) UNIQUE
#  index_conversation_video_calls_on_conversation_id_and_status  (conversation_id,status)
#  index_conversation_video_calls_on_token                       (token) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#  fk_rails_...  (created_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (ended_by_id => users.id) ON DELETE => nullify
#

# Video call room of one conversation. Media goes peer to peer (WebRTC) between the agent's
# dashboard and the contact's browser; Chatwoot only relays signaling through VideoCallChannel.
# The contact joins through the public link /video-call/:token, which is a random 256-bit token,
# works only for this room and dies when the call ends or expires.
class ConversationVideoCall < ApplicationRecord
  include NumberedCall

  TOKEN_FORMAT = /\A[a-f0-9]{64}\z/
  DEFAULT_ICE_SERVERS = [{ urls: ['stun:stun.l.google.com:19302', 'stun:stun1.l.google.com:19302'] }].freeze
  # Once the contact is in, the room stays open up to this long (the agent normally hangs up first).
  MAX_CALL_DURATION = 4.hours

  belongs_to :account
  belongs_to :conversation
  belongs_to :message, optional: true
  belongs_to :created_by, class_name: 'User', optional: true
  belongs_to :ended_by, class_name: 'User', optional: true

  enum :status, { live: 0, ended: 1 }

  before_validation :assign_token, on: :create
  validates :token, presence: true, format: { with: TOKEN_FORMAT }
  validates :expires_at, presence: true

  scope :open_now, -> { live.where('expires_at > ?', Time.current) }

  # Minutes the contact has to open the link (VIDEO_CALL_LINK_TTL_MINUTES, 3 to 240, default 30).
  def self.link_ttl
    ENV.fetch('VIDEO_CALL_LINK_TTL_MINUTES', '30').to_i.clamp(3, 240).minutes
  end

  # STUN by default (free, only finds the public address). VIDEO_CALL_ICE_SERVERS takes a JSON
  # array in the RTCIceServer format to add a TURN server later without code changes.
  def self.ice_servers
    raw = ENV.fetch('VIDEO_CALL_ICE_SERVERS', '').strip
    return DEFAULT_ICE_SERVERS if raw.blank?

    parsed = JSON.parse(raw)
    parsed.is_a?(Array) && parsed.all?(Hash) ? parsed : DEFAULT_ICE_SERVERS
  rescue JSON::ParserError
    DEFAULT_ICE_SERVERS
  end

  def self.find_usable_by_token(token)
    return unless token.to_s.match?(TOKEN_FORMAT)

    open_now.find_by(token: token.to_s)
  end

  def usable?
    live? && expires_at.future?
  end

  def public_url
    "#{ENV.fetch('FRONTEND_URL', '').chomp('/')}/video-call/#{token}"
  end

  def link_minutes
    (self.class.link_ttl / 60).to_i
  end

  # First time the contact opens the room: from now on the link deadline no longer applies.
  def guest_joined!
    return if guest_joined_at.present?

    update!(guest_joined_at: Time.current, expires_at: [expires_at, MAX_CALL_DURATION.from_now].max)
  end

  def duration_seconds
    return 0 if guest_joined_at.blank?

    ((ended_at || Time.current) - guest_joined_at).to_i
  end

  def payload
    {
      id: id,
      display_id: display_id,
      conversation_id: conversation.display_id,
      status: status,
      usable: usable?,
      link: usable? ? public_url : nil,
      link_sent: link_sent,
      link_minutes: link_minutes,
      expires_at: expires_at.to_i,
      guest_joined_at: guest_joined_at&.to_i,
      created_by: created_by&.available_name,
      ice_servers: self.class.ice_servers
    }
  end

  private

  def assign_token
    self.token ||= SecureRandom.hex(32)
  end
end
