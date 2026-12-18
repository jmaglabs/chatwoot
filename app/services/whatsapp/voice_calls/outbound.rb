# Agent calls a customer through a WhatsApp Cloud API inbox (business-initiated call).
#
#   outbound = Whatsapp::VoiceCalls::Outbound.new(conversation: conversation, user: Current.user)
#   outbound.status                 # what the "Ligar" panel shows (permission, limits, blockers)
#   outbound.request_permission!(body) # interactive call_permission_request message in the conversation
#   outbound.dial!(sdp_offer)       # POST /calls action=connect, returns the WhatsappVoiceCall
#
# Meta only connects a business-initiated call when the customer granted call permission
# (temporary for 7 days, or permanent). The browser builds the WebRTC offer; Meta's answer
# comes back through the `calls` webhook. The inbox token never leaves the server.
class Whatsapp::VoiceCalls::Outbound
  class Blocked < StandardError
    attr_reader :reason

    def initialize(reason)
      super(reason)
      @reason = reason
    end
  end

  START_CALL = 'start_call'.freeze
  SEND_REQUEST = 'send_call_permission_request'.freeze

  attr_reader :conversation, :user

  def initialize(conversation:, user:)
    @conversation = conversation
    @user = user
  end

  # nil when the agent may call (or ask for permission) now; otherwise a reason key.
  def blocked_reason
    channel_blocked_reason || contact_blocked_reason || brakes_blocked_reason
  end

  def status
    payload = { blocked_reason: blocked_reason, messaging_window_open: conversation.can_reply?,
                request: request_payload, live_call: live_call&.push_payload }
    return payload.merge(permission: nil, can_start_call: false, can_request_permission: false) if payload[:blocked_reason]

    payload.merge(capture: channel.voice_call_capture_settings.slice(:record, :transcribe)).merge(meta_permission_payload)
  end

  def request_permission!(body)
    ensure_allowed!
    raise Blocked, 'outside_messaging_window' unless conversation.can_reply?

    conversation.messages.create!(
      account_id: conversation.account_id, inbox_id: inbox.id, message_type: :outgoing, sender: user,
      content: body.to_s.strip.presence || default_request_text,
      content_attributes: { 'whatsapp_call_permission' => { 'type' => 'request', 'state' => 'pending' } }
    )
  end

  def dial!(sdp_offer)
    ensure_allowed!
    raise Blocked, 'invalid_offer' if sdp_offer.to_s.exclude?('v=0')

    call = create_pending_call!(sdp_offer)
    begin
      provider_call_id = api_client.connect(identifier, sdp_offer, callback_data: call.callback_data)
    rescue Whatsapp::VoiceCalls::ApiClient::Error
      call.destroy!
      raise Blocked, 'sip_active' if sip_active?

      raise
    end
    start_call!(call, provider_call_id)
  end

  # Same rule as User#assigned_inboxes, without depending on Current.account.
  # Checked first: agents outside the inbox must not see anything about the conversation.
  def inbox_member?
    account_user = user.account_users.find_by(account_id: conversation.account_id)
    return false if account_user.blank?

    account_user.administrator? || inbox.inbox_members.exists?(user_id: user.id)
  end

  private

  def channel_blocked_reason
    return 'not_inbox_member' unless inbox_member?
    return 'not_whatsapp_cloud' unless channel.is_a?(Channel::Whatsapp) && channel.provider == 'whatsapp_cloud'

    'disabled' unless channel.make_voice_calls?
  end

  def contact_blocked_reason
    return 'contact_blocked' if conversation.contact&.blocked?

    'no_identifier' if identifier.blank?
  end

  # "Freios de envio": emergency pause of the account and sending hours of the inbox.
  def brakes_blocked_reason
    return 'account_paused' if CrmSendSetting.paused?(conversation.account_id)

    'outside_hours' unless inside_sending_hours?
  end

  def channel
    @channel ||= inbox.channel
  end

  def inbox
    @inbox ||= conversation.inbox
  end

  # WhatsApp number (digits) or BSUID that answers this conversation, like outgoing messages use.
  def identifier
    @identifier ||= conversation.contact_inbox&.source_id.to_s.presence
  end

  def api_client
    @api_client ||= Whatsapp::VoiceCalls::ApiClient.new(channel)
  end

  # Asked only after Meta refused something: the number may be tied to another calling system again.
  def sip_active?
    Whatsapp::VoiceCalls::SipStatus.active_at_meta?(channel)
  end

  def ensure_allowed!
    reason = blocked_reason
    raise Blocked, reason if reason
    raise Blocked, 'call_in_progress' if live_call
  end

  def live_call
    return @live_call if defined?(@live_call)

    @live_call = WhatsappVoiceCall.live.where(inbox_id: inbox.id, contact_id: conversation.contact_id).order(:id).last
  end

  # "Freios de envio" of the inbox: the sending window applies to calls too, when the guard is on.
  def inside_sending_hours?
    guard = inbox.crm_send_guard
    return true unless guard&.enabled?

    Crm::Outbound::Scheduler.new(guard).window_open?(Time.current)
  end

  def create_pending_call!(sdp_offer)
    WhatsappVoiceCall.create!(
      account_id: conversation.account_id, inbox: inbox, contact_id: conversation.contact_id, conversation: conversation,
      agent: user, direction: 'outbound', status: 'dialing', sdp_offer: sdp_offer,
      provider_call_id: "pending-#{SecureRandom.uuid}", details: { 'to' => identifier, 'captures_requested' => channel.voice_call_captures }
    )
  end

  def start_call!(call, provider_call_id)
    call.with_lock do
      # The connect webhook may already have matched the call by callback data and stored the id.
      call.update!(provider_call_id: provider_call_id) if call.provider_call_id.start_with?('pending-')
    end
    Whatsapp::VoiceCalls::Notifier.new(call).updated!
    Whatsapp::VoiceCalls::RingTimeoutJob.set(wait: WhatsappVoiceCall::DIAL_WINDOW).perform_later(call.id)
    call
  end

  def meta_permission_payload
    data = api_client.call_permissions(identifier)
    actions = Array(data['actions'])
    {
      permission: { status: data.dig('permission', 'status'),
                    expires_at: (data.dig('permission', 'expiration_time') || data.dig('permission', 'expiration'))&.to_i },
      can_start_call: action_allowed?(actions, START_CALL),
      can_request_permission: action_allowed?(actions, SEND_REQUEST),
      limits: actions.to_h { |action| [action['action_name'], Array(action['limits'])] }
    }
  rescue Whatsapp::VoiceCalls::ApiClient::Error => e
    denied = { permission: nil, can_start_call: false, can_request_permission: false }
    return denied.merge(blocked_reason: 'sip_active') if sip_active?

    denied.merge(meta_error: e.message, meta_error_code: e.code)
  end

  def action_allowed?(actions, name)
    actions.find { |action| action['action_name'] == name }&.dig('can_perform_action') == true
  end

  def request_payload
    message = Whatsapp::VoiceCalls::PermissionReply.last_request(conversation)
    return if message.blank?

    data = message.content_attributes['whatsapp_call_permission'] || {}
    { message_id: message.id, state: message.failed? ? 'failed' : data['state'], requested_at: message.created_at.to_i,
      responded_at: data['responded_at'], expires_at: data['expires_at'], permanent: data['permanent'] == true }
  end

  def default_request_text
    locale = conversation.account.locale.to_s.tr('-', '_')
    locale = I18n.default_locale unless I18n.available_locales.map(&:to_s).include?(locale)
    I18n.with_locale(locale) { I18n.t('whatsapp_voice_calls.permission.request_text') }
  end
end
