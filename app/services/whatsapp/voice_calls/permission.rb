# Call permission of one contact, for the "Ligar" panel (JMAG Labs fork).
#
#   Whatsapp::VoiceCalls::Permission.new(conversation: conversation, channel: channel, identifier: '5511...').payload
#
# Meta decides: GET /<PHONE_NUMBER_ID>/call_permissions says the permission (no_permission, temporary until
# `expiration_time`, permanent) and whether the business may start a call or send a permission request now,
# with the request limits (1 per 24 hours, 2 per 7 days). The answer is kept for CACHE_TTL, so opening the
# panel again does not ask Meta each time; a reply of the customer, a new request or a refused call clear it.
#
# The local history (the customer's answers that arrived by webhook, `call_permission_reply`) fills the gaps:
#   - Meta could not be read (network, rate limit): a reply that is still valid lets the agent try the call;
#     Meta refuses it at `connect` (138006) when the permission is gone.
#   - Meta says no permission while the history says yes: the panel says the permission is no longer valid
#     (taken back by the customer or by WhatsApp after unanswered calls).
#   - Meta gave no expiry for a temporary permission: the expiry of the reply is shown.
class Whatsapp::VoiceCalls::Permission
  ATTRIBUTE = 'whatsapp_call_permission'.freeze
  CACHE_TTL = 1.minute
  START_CALL = 'start_call'.freeze
  SEND_REQUEST = 'send_call_permission_request'.freeze
  GRANTED = %w[temporary permanent].freeze
  # Meta limits for permission requests (free-form and template together), per business and customer.
  REQUEST_LIMITS = { 'day' => [24.hours, 1], 'week' => [7.days, 2] }.freeze
  PERIODS = { 'PT24H' => 'day', 'P1D' => 'day', 'P7D' => 'week' }.freeze
  # Errors after which the history may still let the agent try: Meta did not say anything about the permission.
  TRANSIENT_ERRORS = ['network', 4, 613, 80_007, 130_429].freeze
  JSON_ATTRIBUTE = "(content_attributes #>> '{}')::jsonb -> ? ->> 'type' = ?".freeze

  def self.cache_key(channel, identifier)
    "whatsapp_call_permission:#{channel.id}:#{Digest::SHA256.hexdigest(identifier.to_s)}"
  end

  def self.forget(channel, identifier)
    Rails.cache.delete(cache_key(channel, identifier)) if channel && identifier.present?
  end

  def initialize(conversation:, channel:, identifier:)
    @conversation = conversation
    @channel = channel
    @identifier = identifier
  end

  def payload
    answer = meta_answer
    answer[:data] ? from_meta(answer) : from_history(answer[:error])
  end

  private

  attr_reader :conversation, :channel, :identifier

  def meta_answer
    cached = Rails.cache.read(self.class.cache_key(channel, identifier))
    return cached if cached.is_a?(Hash) && cached[:data]

    answer = { data: Whatsapp::VoiceCalls::ApiClient.new(channel).call_permissions(identifier), checked_at: Time.zone.now.to_i }
    Rails.cache.write(self.class.cache_key(channel, identifier), answer, expires_in: CACHE_TTL)
    answer
  rescue Whatsapp::VoiceCalls::ApiClient::Error => e
    { error: e }
  end

  def from_meta(answer)
    data = answer[:data]
    actions = Array(data['actions'])
    status = data.dig('permission', 'status')
    {
      permission: { status: status, expires_at: meta_expiry(data, status), source: 'meta', checked_at: answer[:checked_at] },
      can_start_call: action_allowed?(actions, START_CALL),
      can_request_permission: action_allowed?(actions, SEND_REQUEST),
      limits: actions.to_h { |action| [action['action_name'], Array(action['limits'])] },
      request_limits: meta_request_limits(actions) || local_request_limits,
      history_permission: GRANTED.include?(status) ? nil : valid_history
    }
  end

  def from_history(error)
    valid = valid_history
    limits = local_request_limits
    {
      permission: valid&.merge(source: 'history'),
      can_start_call: valid.present? && TRANSIENT_ERRORS.include?(error.code),
      can_request_permission: limits.all? { |limit| limit[:used] < limit[:max] },
      request_limits: limits, history_permission: nil,
      meta_error: Whatsapp::VoiceCalls::MetaErrorText.text(error.code, error.message, conversation.account), meta_error_code: error.code
    }
  end

  def meta_expiry(data, status)
    expiry = (data.dig('permission', 'expiration_time') || data.dig('permission', 'expiration')).presence&.to_i
    return expiry if expiry || status != 'temporary'

    history = last_reply_state
    history[:expires_at] if history&.dig(:status) == 'temporary'
  end

  def action_allowed?(actions, name)
    actions.find { |action| action['action_name'] == name }&.dig('can_perform_action') == true
  end

  def meta_request_limits(actions)
    limits = Array(actions.find { |action| action['action_name'] == SEND_REQUEST }&.dig('limits'))
    entries = limits.filter_map do |limit|
      period = PERIODS[limit['time_period']]
      next if period.blank?

      { period: period, used: limit['current_usage'].to_i, max: limit['max_allowed'].to_i,
        resets_at: limit['limit_expiration_time'].presence&.to_i, source: 'meta' }
    end
    entries.presence
  end

  # Requests that left Chatwoot in the last 24 hours and 7 days (failed ones do not count at Meta).
  def local_request_limits
    sent = Message.outgoing.where(conversation_id: conversation_ids).where(JSON_ATTRIBUTE, ATTRIBUTE, 'request')
                  .where.not(status: :failed).where('created_at > ?', 7.days.ago).pluck(:created_at)
    REQUEST_LIMITS.map do |period, (length, max)|
      in_period = sent.select { |time| time > length.ago }
      { period: period, used: in_period.size, max: max, resets_at: in_period.size >= max ? (in_period.min + length).to_i : nil,
        source: 'history' }
    end
  end

  # Last answer of the customer that still lets us call, from the webhook history.
  def valid_history
    state = last_reply_state
    return if state.blank?
    return state if state[:status] == 'permanent'

    state if state[:status] == 'temporary' && state[:expires_at].to_i > Time.zone.now.to_i
  end

  def last_reply_state
    return @last_reply_state if defined?(@last_reply_state)

    message = Message.activity.where(conversation_id: conversation_ids).where(JSON_ATTRIBUTE, ATTRIBUTE, 'reply')
                     .order(created_at: :desc, id: :desc).first
    @last_reply_state = message && reply_state(message.content_attributes[ATTRIBUTE] || {})
  end

  def reply_state(data)
    return { status: 'rejected', responded_at: data['responded_at'] } if data['state'] != 'accepted'

    { status: data['permanent'] ? 'permanent' : 'temporary', expires_at: data['expires_at'], responded_at: data['responded_at'] }
  end

  def conversation_ids
    conversation.contact_inbox&.conversations&.select(:id) || conversation.id
  end
end
