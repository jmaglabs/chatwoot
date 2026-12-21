# A WhatsApp Cloud API voice call of an inbox (Meta Calling API).
#   inbound:  the customer called (user-initiated): ringing -> accepting -> in_progress -> ...
#   outbound: an agent called the customer (business-initiated): dialing -> in_progress -> ...
# Written for the JMAG Labs fork; independent of the Enterprise `calls` table.
#
# SDP columns: inbound keeps Meta's offer in sdp_offer and the agent's answer in sdp_answer;
# outbound keeps the agent's offer in sdp_offer and Meta's answer in sdp_answer.
# == Schema Information
#
# Table name: whatsapp_voice_calls
#
#  id               :bigint           not null, primary key
#  answered_at      :datetime
#  details          :jsonb            not null
#  direction        :string           default("inbound"), not null
#  duration_seconds :integer
#  ended_at         :datetime
#  error_code       :integer
#  error_message    :string
#  meta_status      :string
#  sdp_answer       :text
#  sdp_offer        :text
#  status           :string           default("ringing"), not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  account_id       :bigint           not null
#  agent_id         :bigint
#  contact_id       :bigint
#  conversation_id  :bigint
#  display_id       :integer
#  inbox_id         :bigint           not null
#  message_id       :bigint
#  provider_call_id :string           not null
#
# Indexes
#
#  index_whatsapp_voice_calls_on_account_id                 (account_id)
#  index_whatsapp_voice_calls_on_account_id_and_created_at  (account_id,created_at)
#  index_whatsapp_voice_calls_on_account_id_and_display_id  (account_id,display_id) UNIQUE
#  index_whatsapp_voice_calls_on_agent_id                   (agent_id)
#  index_whatsapp_voice_calls_on_contact_id                 (contact_id)
#  index_whatsapp_voice_calls_on_conversation_id            (conversation_id)
#  index_whatsapp_voice_calls_on_inbox_id                   (inbox_id)
#  index_whatsapp_voice_calls_on_inbox_id_and_status        (inbox_id,status)
#  index_whatsapp_voice_calls_on_message_id                 (message_id)
#  index_whatsapp_voice_calls_on_provider_call_id           (provider_call_id) UNIQUE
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
class WhatsappVoiceCall < ApplicationRecord
  include NumberedCall
  include WhatsappVoiceCallCaptures

  RING_WINDOW = 60.seconds
  DIAL_WINDOW = 90.seconds
  DIRECTIONS = %w[inbound outbound].freeze
  STATUSES = %w[ringing accepting dialing in_progress completed missed rejected failed].freeze
  LIVE_STATUSES = %w[ringing accepting dialing in_progress].freeze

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
  scope :ringing, -> { where(status: 'ringing') }
  scope :inbound, -> { where(direction: 'inbound') }
  scope :outbound, -> { where(direction: 'outbound') }

  after_save :record_service_window, if: -> { saved_change_to_id? || saved_change_to_status? || saved_change_to_answered_at? }

  STATUSES.each do |value|
    define_method("#{value}?") { status == value }
  end

  def live?
    LIVE_STATUSES.include?(status)
  end

  def ended?
    !live?
  end

  def outbound?
    direction == 'outbound'
  end

  def inbound?
    !outbound?
  end

  # Sent as biz_opaque_callback_data: lets the webhook find an outbound call before its Meta id is stored.
  def callback_data
    "chatwoot-call-#{id}"
  end

  def ring_expires_at
    created_at + (outbound? ? DIAL_WINDOW : RING_WINDOW)
  end

  # Pushed to agents through ActionCable and returned by the API. The SDP offer is only exposed by #show.
  def push_payload
    {
      id: id,
      display_id: display_id,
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
      error_code: error_code,
      problem: details['problem'],
      has_sdp_answer: outbound? && sdp_answer.present?
    }.merge(timestamps_payload)
  end

  private

  # A call moves the 24 hour window like a message does (see Whatsapp::ServiceWindow::Policy).
  def record_service_window
    Whatsapp::ServiceWindow::Recorder.new(conversation).call(self) if conversation.present?
  end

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
