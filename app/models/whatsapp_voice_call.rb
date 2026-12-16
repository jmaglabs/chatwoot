# A WhatsApp Cloud API voice call received by an inbox (Meta Calling API, user-initiated).
# Written for the JMAG Labs fork; independent of the Enterprise `calls` table.
class WhatsappVoiceCall < ApplicationRecord
  RING_WINDOW = 60.seconds
  STATUSES = %w[ringing accepting in_progress completed missed rejected failed].freeze
  LIVE_STATUSES = %w[ringing accepting in_progress].freeze

  belongs_to :account
  belongs_to :inbox
  belongs_to :contact, optional: true
  belongs_to :conversation, optional: true
  belongs_to :message, optional: true
  belongs_to :agent, class_name: 'User', optional: true

  validates :provider_call_id, presence: true, uniqueness: true
  validates :status, inclusion: { in: STATUSES }
  validates :direction, inclusion: { in: %w[inbound] }

  scope :live, -> { where(status: LIVE_STATUSES) }
  scope :ringing, -> { where(status: 'ringing') }

  STATUSES.each do |value|
    define_method("#{value}?") { status == value }
  end

  def live?
    LIVE_STATUSES.include?(status)
  end

  def ended?
    !live?
  end

  def ring_expires_at
    created_at + RING_WINDOW
  end

  # Pushed to agents through ActionCable and returned by the API. The SDP offer is only exposed by #show.
  def push_payload
    {
      id: id,
      account_id: account_id,
      inbox_id: inbox_id,
      inbox_name: inbox&.name,
      conversation_id: conversation&.display_id,
      status: status,
      direction: direction,
      agent_id: agent_id,
      agent_name: agent&.available_name,
      contact: contact_payload,
      duration_seconds: duration_seconds,
      error_code: error_code
    }.merge(timestamps_payload)
  end

  private

  def timestamps_payload
    {
      created_at: created_at&.to_i,
      ring_expires_at: created_at && ring_expires_at.to_i,
      answered_at: answered_at&.to_i,
      ended_at: ended_at&.to_i
    }
  end

  def contact_payload
    return if contact.blank?

    {
      id: contact.id,
      name: contact.name,
      phone_number: contact.phone_number,
      thumbnail: contact.avatar_url
    }
  end
end
