# A call of a "Ligação (Twilio)" inbox (Channel::TwilioVoice), made or answered in the browser.
#   inbound:  the customer called; they wait in a conference with hold music while the inbox
#             agents are notified; the first agent who accepts joins it:
#             ringing -> accepting -> in_progress -> completed | missed | failed
#   outbound: an agent called from the browser (<Dial><Number>):
#             dialing -> in_progress -> completed | missed (no answer) | rejected (busy) | failed
#   inbound answered by the AI (details['ai'], TwilioVoice::Ai): in_progress with no agent while the AI talks,
#             then completed, or ringing for the agents when the AI passes it on (details['ai']['handed_off_at'])
# Uses the same status names as WhatsappVoiceCall, so the "Ligações" report counts both.
# == Schema Information
#
# Table name: twilio_voice_calls
#
#  id                 :bigint           not null, primary key
#  answered_at        :datetime
#  conference_name    :string
#  customer_call_sid  :string
#  details            :jsonb            not null
#  direction          :string           default("inbound"), not null
#  duration_seconds   :integer
#  ended_at           :datetime
#  error_code         :integer
#  error_message      :string
#  from_number        :string
#  recording_duration :integer
#  recording_sid      :string
#  status             :string           default("ringing"), not null
#  to_number          :string
#  twilio_status      :string
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  account_id         :bigint           not null
#  agent_id           :bigint
#  contact_id         :bigint
#  conversation_id    :bigint
#  display_id         :integer
#  inbox_id           :bigint           not null
#  message_id         :bigint
#  provider_call_id   :string           not null
#
# Indexes
#
#  index_twilio_voice_calls_on_account_id_and_created_at  (account_id,created_at)
#  index_twilio_voice_calls_on_account_id_and_display_id  (account_id,display_id) UNIQUE
#  index_twilio_voice_calls_on_agent_id                   (agent_id)
#  index_twilio_voice_calls_on_contact_id                 (contact_id)
#  index_twilio_voice_calls_on_conversation_id            (conversation_id)
#  index_twilio_voice_calls_on_customer_call_sid          (customer_call_sid)
#  index_twilio_voice_calls_on_inbox_id_and_status        (inbox_id,status)
#  index_twilio_voice_calls_on_provider_call_id           (provider_call_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (agent_id => users.id) ON DELETE => nullify
#  fk_rails_...  (contact_id => contacts.id) ON DELETE => nullify
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => nullify
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#  fk_rails_...  (message_id => messages.id) ON DELETE => nullify
#
class TwilioVoiceCall < ApplicationRecord
  include NumberedCall

  DIRECTIONS = %w[inbound outbound].freeze
  STATUSES = %w[ringing accepting dialing in_progress completed missed rejected failed].freeze
  LIVE_STATUSES = %w[ringing accepting dialing in_progress].freeze
  # Seconds an accepted call may wait for the agent's browser to join; after that it ends as missed.
  ACCEPT_WINDOW = 30.seconds

  belongs_to :account
  belongs_to :inbox
  belongs_to :contact, optional: true
  belongs_to :conversation, optional: true
  belongs_to :message, optional: true
  belongs_to :agent, class_name: 'User', optional: true

  validates :provider_call_id, presence: true, uniqueness: true
  validates :status, inclusion: { in: STATUSES }
  validates :direction, inclusion: { in: DIRECTIONS }

  scope :live, -> { where(status: LIVE_STATUSES) }
  scope :inbound, -> { where(direction: 'inbound') }
  scope :outbound, -> { where(direction: 'outbound') }
  scope :transferring_to, ->(user_ids) { where("details->'transfer'->>'to' IN (?)", Array(user_ids).map(&:to_s)) }
  scope :transfer_ringing, -> { where(status: 'in_progress').where("details->'transfer'->>'state' = 'ringing'") }
  # Ringing for the agents since `time`: from the AI handoff when the AI answered first.
  scope :ringing_since, lambda { |time|
    where(status: 'ringing')
      .where("COALESCE(to_timestamp((details->'ai'->>'handed_off_at')::bigint), twilio_voice_calls.created_at) >= ?", time)
  }

  STATUSES.each do |value|
    define_method("#{value}?") { status == value }
  end

  def live?
    LIVE_STATUSES.include?(status)
  end

  def outbound?
    direction == 'outbound'
  end

  # When the agents' ringing started: the AI handoff, or the arrival of the call.
  def ringing_since
    handed_off_at = details.dig('ai', 'handed_off_at')
    handed_off_at.present? ? Time.zone.at(handed_off_at.to_i) : created_at
  end

  # The AI answered and never passed the call on (a call passed on and missed only got a message from it).
  def answered_by_ai?
    inbound? && agent_id.nil? && details.dig('ai', 'started_at').present? && details.dig('ai', 'handed_off_at').blank?
  end

  def ai_message?
    inbound? && agent_id.nil? && details.dig('ai', 'mode') == 'message'
  end

  def inbound?
    !outbound?
  end

  def channel
    inbox.channel
  end

  # Pending transfer to another agent (TwilioVoice::Transfer), nil when there is none or the call ended.
  def transfer
    details['transfer'] if live?
  end

  def transferable_by?(user)
    in_progress? && transfer.blank? && agent_id == user.id && customer_call_sid.present?
  end

  def transfer_ringing_for?(user)
    transfer.present? && transfer['state'] == 'ringing' && transfer['to'] == user.id
  end

  # The agent whose browser may join the call now.
  def expected_agent_id
    transfer.present? ? transfer['to'] : agent_id
  end

  # The customer waits in (or was moved to) a conference: every received call, and a made call after a transfer.
  def customer_in_conference?
    inbound? || details['in_conference'].present?
  end

  # The Twilio leg that ends the whole call: the customer's, or the agent's browser when it dialed the customer.
  def main_call_sid
    sid = customer_in_conference? ? customer_call_sid : provider_call_id
    sid unless sid.to_s.start_with?('pending-')
  end

  # Recordings of the call in order: a transferred call has one per agent.
  def recording_sids
    details['recording_sids'].presence || [recording_sid].compact
  end

  # Ends the call once: the first final status wins, later callbacks only fill missing data.
  def finish!(status:, duration: nil, twilio_status: nil, error_code: nil, error_message: nil)
    with_lock do
      next false unless live?

      update!(status: final_status(status), ended_at: Time.current, twilio_status: twilio_status || self.twilio_status,
              duration_seconds: final_duration(duration), error_code: error_code, error_message: error_message&.truncate(250))
    end
  end

  def mark_answered!
    with_lock do
      next false if answered_at.present? || !live?

      update!(status: 'in_progress', answered_at: Time.current)
    end
  end

  # Pushed to the inbox agents through ActionCable and returned by the API.
  def push_payload
    slice(:id, :display_id, :account_id, :inbox_id, :status, :direction, :agent_id, :from_number, :to_number,
          :duration_seconds, :recording_duration, :error_code).symbolize_keys.merge(
            inbox_name: inbox&.name, inbox_phone_number: inbox&.channel.try(:phone_number),
            conversation_id: conversation&.display_id, agent_name: agent&.available_name,
            contact: contact_payload, has_recording: recording_sid.present?, recordings_count: recording_sids.size,
            transfer: transfer_payload
          ).merge(timestamps_payload)
  end

  private

  # A call nobody answered is "missed", but once answered, a late "missed" means it simply ended.
  def final_status(status)
    answered_at.present? && status == 'missed' ? 'completed' : status
  end

  def final_duration(duration)
    return if answered_at.blank?

    duration.presence || talk_seconds
  end

  def timestamps_payload
    { created_at: created_at&.to_i, answered_at: answered_at&.to_i, ended_at: ended_at&.to_i }
  end

  def transfer_payload
    return if transfer.blank?

    names = User.where(id: transfer.values_at('from', 'to')).index_by(&:id).transform_values(&:available_name)
    { state: transfer['state'], returned: transfer['returned'], declined: transfer['declined'], started_at: transfer['at'],
      from_agent_id: transfer['from'], from_agent_name: names[transfer['from']],
      to_agent_id: transfer['to'], to_agent_name: names[transfer['to']] }
  end

  def talk_seconds
    return if answered_at.blank?

    (Time.current - answered_at).round
  end

  def contact_payload
    return if contact.blank?

    { id: contact.id, name: contact.name, phone_number: contact.phone_number, thumbnail: contact.avatar_url }
  end
end
