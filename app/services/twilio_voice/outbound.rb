# Agent calls a number from a "Ligação (Twilio)" inbox, in the browser.
#
#   outbound = TwilioVoice::Outbound.new(inbox: inbox, user: Current.user, to: '+5511…', conversation: conv)
#   outbound.blocked_reason   # nil, or why the "Ligar" button is off
#   call = outbound.start!    # TwilioVoiceCall in `dialing`; the browser then does
#                             # device.connect({ params: { CallId: call.id } })
#
# The browser only sends the call id: the number, caller ID and recording come from this record,
# and the TwiML App webhook checks that the browser identity is the agent who started it.
# `to` wins over the conversation's contact number (Discador); without `to` the contact's number is used.
class TwilioVoice::Outbound
  class Blocked < StandardError
    attr_reader :reason

    def initialize(reason)
      super(reason)
      @reason = reason
    end
  end

  # The browser must reach the TwiML App before this, or the call is dropped.
  CONNECT_WINDOW = 60.seconds
  # Brazilian area codes (DDD) in use.
  BR_AREA_CODES = %w[
    11 12 13 14 15 16 17 18 19 21 22 24 27 28 31 32 33 34 35 37 38 41 42 43 44 45 46 47 48 49
    51 53 54 55 61 62 63 64 65 66 67 68 69 71 73 74 75 77 79 81 82 83 84 85 86 87 88 89
    91 92 93 94 95 96 97 98 99
  ].freeze

  attr_reader :inbox, :user

  def initialize(inbox:, user:, to: nil, conversation: nil)
    @inbox = inbox
    @user = user
    @to = to
    @conversation = conversation
  end

  def self.member?(user, inbox)
    account_user = user.account_users.find_by(account_id: inbox.account_id)
    return false if account_user.blank?

    account_user.administrator? || inbox.inbox_members.exists?(user_id: user.id)
  end

  def blocked_reason
    return 'not_inbox_member' unless self.class.member?(user, inbox)
    return 'not_twilio_voice' unless inbox.twilio_voice?
    return 'unavailable' unless Channel::TwilioVoice.available?

    number_blocked_reason || brakes_blocked_reason
  end

  # A typed Brazilian number without the country code ("21 99959-8465") gets +55 on a Brazilian inbox.
  def number
    @number ||= @to.present? ? normalize_typed(@to) : normalize(contact&.phone_number)
  end

  # The agent's outbound call still going on. A call left behind (browser lost it, final callback missing)
  # is checked and closed instead of blocking forever: see TwilioVoice::LiveCallCheck.
  def live_call
    TwilioVoiceCall.live.outbound.where(agent_id: user.id).order(:id).find do |call|
      TwilioVoice::LiveCallCheck.new(call).still_live?
    end
  end

  def start!
    reason = blocked_reason
    raise Blocked, reason if reason

    call = create_single_call!
    TwilioVoice::Notifier.new(call).updated!
    TwilioVoice::RingTimeoutJob.set(wait: CONNECT_WINDOW + channel.ring_seconds.seconds).perform_later(call.id)
    call
  end

  private

  def channel
    inbox.channel
  end

  def contact
    @conversation&.contact
  end

  # The conversation's contact only when the number dialed is theirs; a typed number finds its own contact.
  def contact_for_number
    contact if contact && normalize(contact.phone_number) == number
  end

  def number_blocked_reason
    return 'invalid_number' unless Channel::TwilioVoice::E164.match?(number.to_s)
    return 'own_number' if number == channel.phone_number
    return ContactBlacklist::CODE if ContactBlacklist.address_blocked?(inbox.account, phone: number)

    'contact_blocked' if contact_for_number&.blocked? || number_contact_blocked?
  end

  def number_contact_blocked?
    inbox.account.contacts.exists?(phone_number: number, blocked: true)
  end

  # "Freios de envio": emergency pause of the account and sending hours of the inbox.
  def brakes_blocked_reason
    return 'account_paused' if CrmSendSetting.paused?(inbox.account_id)

    'outside_hours' unless inside_sending_hours?
  end

  def inside_sending_hours?
    guard = inbox.crm_send_guard
    return true unless guard&.enabled?

    Crm::Outbound::Scheduler.new(guard).window_open?(Time.current)
  end

  def normalize(value)
    digits = value.to_s.gsub(/[^\d+]/, '')
    return if digits.blank?

    digits.start_with?('+') ? digits : "+#{digits}"
  end

  def normalize_typed(value)
    typed = normalize(value)
    return typed unless typed && channel.phone_number.to_s.start_with?('+55')

    national = typed.delete_prefix('+')
    brazilian_national?(national) ? "+55#{national}" : typed
  end

  # DDD + mobile (9 + 8 digits) or DDD + landline (2-5 + 7 digits).
  def brazilian_national?(digits)
    return false unless BR_AREA_CODES.include?(digits[0, 2])

    (digits.length == 11 && digits[2] == '9') || (digits.length == 10 && '2345'.include?(digits[2]))
  end

  # The agent's row lock makes a double click start one call, not two.
  def create_single_call!
    user.with_lock do
      raise Blocked, 'call_in_progress' if live_call

      call_contact, conversation = TwilioVoice::ConversationResolver.new(
        inbox: inbox, number: number, contact: contact_for_number, conversation: @conversation
      ).perform
      ensure_role_opens!(conversation)
      create_call!(call_contact, conversation)
    end
  end

  # The number can have a conversation of someone else. A new one is of who called.
  def ensure_role_opens!(conversation)
    role_scope = Conversations::RoleScope.for(inbox.account, user)
    raise Blocked, 'conversation_restricted' unless conversation.previously_new_record? || role_scope.allows?(conversation)

    role_scope.join!(conversation)
  end

  def create_call!(call_contact, conversation)
    TwilioVoiceCall.create!(
      account_id: inbox.account_id, inbox: inbox, contact: call_contact, conversation: conversation, agent: user,
      direction: 'outbound', status: 'dialing', provider_call_id: "pending-#{SecureRandom.uuid}",
      from_number: channel.phone_number, to_number: number
    )
  end
end
