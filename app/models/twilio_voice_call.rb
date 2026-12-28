# A call of a "Ligação (Twilio)" inbox (Channel::TwilioVoice), made or answered in the browser.
#   inbound:  the customer called; they wait in a conference with hold music while the inbox
#             agents are notified; the first agent who accepts joins it:
#             ringing -> accepting -> in_progress -> completed | missed | failed
#   outbound: an agent called from the browser (<Dial><Number>):
#             dialing -> in_progress -> completed | missed (no answer) | rejected (busy) | failed
#   inbound answered by the AI (details['ai'], TwilioVoice::Ai): in_progress with no agent while the AI talks,
#             then completed, or ringing for the agents when the AI passes it on (details['ai']['handed_off_at'])
#   inbound with a "Menu de atendimento" (details['menu'], TwilioVoice::MenuFlow): in_progress with no agent while the
#             customer chooses, then ringing for the people of the key (details['menu']['ring_user_ids'], nil = all),
#             the AI, or completed by a message of the menu
# Uses the same status names as WhatsappVoiceCall, so the "Ligações" report counts both.
class TwilioVoiceCall < ApplicationRecord
  include NumberedCall
  include TwilioVoiceCallRecordings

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
  # A key of the menu that rings a team or one person: only they see it (no list = everyone of the inbox).
  scope :ringing_for, lambda { |user_id|
    where("details->'menu'->'ring_user_ids' IS NULL OR jsonb_typeof(details->'menu'->'ring_user_ids') <> 'array' " \
          "OR details->'menu'->'ring_user_ids' = '[]'::jsonb OR details->'menu'->'ring_user_ids' @> ?::jsonb", [user_id.to_i].to_json)
  }
  scope :transfer_ringing, -> { where(status: 'in_progress').where("details->'transfer'->>'state' = 'ringing'") }
  # Ringing for the agents since `time`: from the AI handoff when the AI answered first, or from the key of the menu.
  scope :ringing_since, lambda { |time|
    where(status: 'ringing')
      .where("COALESCE(to_timestamp((details->'ai'->>'handed_off_at')::bigint), " \
             "to_timestamp((details->'menu'->>'routed_at')::bigint), twilio_voice_calls.created_at) >= ?", time)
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

  # When the agents' ringing started: the AI handoff, the key of the menu, or the arrival of the call.
  def ringing_since
    started = details.dig('ai', 'handed_off_at').presence || details.dig('menu', 'routed_at').presence
    started ? Time.zone.at(started.to_i) : created_at
  end

  # The customer is listening to the menu and has not chosen yet.
  def in_menu?
    live? && %w[starting choosing].include?(details.dig('menu', 'state'))
  end

  # The people the key of the menu rings (a team or one person); nil rings every agent of the inbox.
  def ring_user_ids
    ids = details.dig('menu', 'ring_user_ids')
    ids.map(&:to_i) if ids.is_a?(Array) && ids.any?
  end

  def rings_for?(user)
    ids = ring_user_ids
    ids.nil? || ids.include?(user.id)
  end

  # "1 · Vendas › 2 · Novos clientes": the keys the customer pressed, for the conversation and the Ligações page.
  def menu_choice_text
    choices = details.dig('menu', 'choices')
    return if choices.blank?

    choices.map { |choice| "#{choice['digit']} · #{choice['label']}" }.join(' › ')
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

  # The team has to hear once about a received call nobody answered, with or without a message left with the AI.
  def missed_notice_due?
    inbound? && missed? && conversation_id.present? && details['missed_notice_at'].blank?
  end

  # "Ana: Missed call from +55…", or that the AI took a message.
  def missed_notice_text
    text = TwilioVoice::Notifier.new(self).log_text
    name = contact&.name.to_s
    text.include?(name) ? text : "#{name}: #{text}"
  end

  # The call alone in the Ligações page, which finds it by its number ("#12").
  def call_log_url
    "#{ENV.fetch('FRONTEND_URL', '').chomp('/')}/app/accounts/#{account_id}/calls?search=%23#{display_id}"
  end

  # What a notification about the call carries (Notification#push_event_data).
  def push_event_data
    slice(:id, :display_id, :inbox_id, :status, :direction, :from_number).symbolize_keys
  end

  # Pushed to the inbox agents through ActionCable and returned by the API.
  def push_payload
    slice(:id, :display_id, :account_id, :inbox_id, :status, :direction, :agent_id, :from_number, :to_number,
          :duration_seconds, :recording_duration, :error_code).symbolize_keys.merge(
            inbox_name: inbox&.name, inbox_phone_number: inbox&.channel.try(:phone_number),
            conversation_id: conversation&.display_id, agent_name: agent&.available_name,
            contact: contact_payload, has_recording: recording_sid.present?, recordings_count: recording_sids.size,
            transfer: transfer_payload, menu_choice: menu_choice_text, in_menu: in_menu?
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
