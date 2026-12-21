# The WhatsApp service window of a conversation right now: open or not, until when and why.
# The only place that calculates it; Conversation#can_reply? (through Conversations::MessageWindowService), the
# conversation payload and the Super Admin all read it here. EndingSoon asks the same to the database, for many at once.
#
# Two windows, never mixed:
#   service window   allows free messages. Counts from the last valid event of the customer.
#   free entry point (ad) only changes what Meta charges. Shown apart, it never allows a message.
class Whatsapp::ServiceWindow::State
  # The calculation of before this feature, used when the automatic control is off.
  LEGACY_DURATION = 24.hours
  # When the agent is warned. The same hour of ENDING_SOON_SECONDS in useMessagingWindow.js.
  ENDING_SOON = 1.hour

  # WAHA drives a regular WhatsApp account (WhatsApp Web), which has no service window.
  def self.applicable?(inbox)
    case inbox&.channel_type
    when 'Channel::Whatsapp' then !inbox.channel.whatsapp_web?
    when 'Channel::TwilioSms' then inbox.channel.medium == 'whatsapp'
    else false
    end
  end

  def self.duration(settings)
    settings.automatic_control? ? settings.standard_duration : LEGACY_DURATION
  end

  def initialize(conversation, settings: Whatsapp::ServiceWindow::Settings.current)
    @conversation = conversation
    @settings = settings
  end

  def open?
    expires_at.present? && Time.current < expires_at
  end

  def ending_soon?
    open? && expires_at <= ENDING_SOON.from_now
  end

  def status
    return 'never_opened' if last_activity_at.blank?

    open? ? 'open' : 'expired'
  end

  def expires_at
    last_activity_at && (last_activity_at + self.class.duration(@settings))
  end

  def last_activity_at
    recorded_activity_at || last_incoming_message_at
  end

  # The event that moved the window last. Nil for a contact without events since this record exists.
  def last_activity_type
    recorded_activity_at ? window.last_activity_type : nil
  end

  # none, waiting (came from an ad, Meta has not confirmed yet), active or expired
  def free_entry_point_status
    return 'none' if window.blank? || !@settings.free_entry_point_enabled?
    return 'active' if window.free_entry_point_expires_at&.future?
    return 'waiting' if waiting_for_free_entry_point?

    window.free_entry_point_expires_at ? 'expired' : 'none'
  end

  def payload
    {
      status: status,
      expires_at: expires_at&.to_i,
      last_activity_at: last_activity_at&.to_i,
      last_activity_type: last_activity_type,
      show_info: @settings.show_window_info?,
      free_entry_point: free_entry_point_payload
    }
  end

  private

  def window
    @window ||= @conversation.contact_inbox&.whatsapp_service_window
  end

  def recorded_activity_at
    window&.last_customer_window_activity_at if @settings.automatic_control?
  end

  def last_incoming_message_at
    return @last_incoming_message_at if defined?(@last_incoming_message_at)

    @last_incoming_message_at = @conversation.messages.where(account_id: @conversation.account_id).incoming.last&.created_at
  end

  # Meta confirms it when the company answers inside the service window of the ad message.
  def waiting_for_free_entry_point?
    ad_at = window.last_ad_interaction_at
    return false if ad_at.blank? || ad_at + LEGACY_DURATION <= Time.current

    window.free_entry_point_started_at.blank? || window.free_entry_point_started_at < ad_at
  end

  def free_entry_point_payload
    fep_status = free_entry_point_status
    return { status: fep_status } unless %w[active expired].include?(fep_status)

    {
      status: fep_status,
      started_at: window.free_entry_point_started_at&.to_i,
      expires_at: window.free_entry_point_expires_at&.to_i,
      expiry_from_meta: window.free_entry_point_expiry_from_meta
    }
  end
end
