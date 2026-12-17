# A call of a "Ligação (Twilio)" inbox (Channel::TwilioVoice), made or answered in the browser.
#   inbound:  the customer called; they wait in a conference with hold music while the inbox
#             agents are notified; the first agent who accepts joins it:
#             ringing -> accepting -> in_progress -> completed | missed | failed
#   outbound: an agent called from the browser (<Dial><Number>):
#             dialing -> in_progress -> completed | missed (no answer) | rejected (busy) | failed
# Uses the same status names as WhatsappVoiceCall, so the "Ligações" report counts both.
class TwilioVoiceCall < ApplicationRecord
  DIRECTIONS = %w[inbound outbound].freeze
  STATUSES = %w[ringing accepting dialing in_progress completed missed rejected failed].freeze
  LIVE_STATUSES = %w[ringing accepting dialing in_progress].freeze
  # Seconds an accepted call may wait for the agent's browser to join before it rings the others again.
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

  STATUSES.each do |value|
    define_method("#{value}?") { status == value }
  end

  def live?
    LIVE_STATUSES.include?(status)
  end

  def outbound?
    direction == 'outbound'
  end

  def inbound?
    !outbound?
  end

  def channel
    inbox.channel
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
    slice(:id, :account_id, :inbox_id, :status, :direction, :agent_id, :from_number, :to_number,
          :duration_seconds, :recording_duration, :error_code).symbolize_keys.merge(
            inbox_name: inbox&.name, inbox_phone_number: inbox&.channel.try(:phone_number),
            conversation_id: conversation&.display_id, agent_name: agent&.available_name,
            contact: contact_payload, has_recording: recording_sid.present?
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

  def talk_seconds
    return if answered_at.blank?

    (Time.current - answered_at).round
  end

  def contact_payload
    return if contact.blank?

    { id: contact.id, name: contact.name, phone_number: contact.phone_number, thumbnail: contact.avatar_url }
  end
end
