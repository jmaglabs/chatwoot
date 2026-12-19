# The only writer of the WhatsApp service window. Called inside the transaction that stores the message, the call or
# the status, so the window is right before anybody hears about the event.
#
# Safe for what webhooks do: twice the same event (event key), out of order (the activity only goes forward) and
# reprocessed (the event is found and nothing is applied again).
#
# A failure here never loses the message or the call: it is reported and the window stays as it was.
class Whatsapp::ServiceWindow::Recorder
  def initialize(conversation, settings: Whatsapp::ServiceWindow::Settings.current)
    @conversation = conversation
    @settings = settings
  end

  # key: the id of the message in WhatsApp. occurred_at: when the customer sent it, by the webhook.
  def customer_message(key:, occurred_at:, message: nil, referral: nil)
    record do
      at = event_time(occurred_at)
      ad_interaction(key, at || Time.current, referral) if referral.present?
      next if at.blank?

      effect, reason = apply('customer_message', at, skip_message: message)
      # A renewal is not logged: the window already has the last activity.
      log("message:#{key}", 'customer_message', at, effect: effect, reason: reason) if effect == 'opened'
    end
  end

  # One event per call, updated while the call goes on. The window is touched once: when the rule is known.
  def call(call)
    return unless @settings.call_events_enabled?

    record do
      type = call_type(call)
      event = events.find_by(event_key: "call:#{call.id}")
      next follow_call(event, type, call.status) if event && event.reason != 'waiting_call'

      at = event_time(call_time(call), arrived_at: call.created_at)
      effect, reason = call_effect(call, type, at)
      log("call:#{call.id}", type, at || call.created_at, effect: effect, reason: reason, direction: call.direction,
                                                          status: call.status, details: { 'call_id' => call.id })
    end
  end

  # Only Meta can say that a Free Entry Point started: status webhook of our answer, with its price type.
  def free_entry_point(occurred_at:, expires_at: nil, meta_id: nil)
    return unless @settings.free_entry_point_enabled?

    record do
      at = event_time(occurred_at) || Time.current
      same_window?(meta_id, at) ? complete_free_entry_point(expires_at, meta_id) : start_free_entry_point(at, expires_at, meta_id)
    end
  end

  private

  def record
    return unless Whatsapp::ServiceWindow::State.applicable?(inbox) && contact_inbox.present?

    ActiveRecord::Base.transaction(requires_new: true) do
      @window = locked_window
      before = @window.attributes
      yield
      contact_inbox.association(:whatsapp_service_window).target = @window
      Whatsapp::ServiceWindow::Notifier.new(@conversation).perform if @window.attributes != before
    end
    nil
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: @conversation.account).capture_exception
    nil
  end

  def locked_window
    window = WhatsappServiceWindow.find_or_create_by!(contact_inbox_id: contact_inbox.id) do |row|
      row.account_id = @conversation.account_id
      row.inbox_id = inbox.id
    end
    window.lock!
  end

  def inbox
    @conversation.inbox
  end

  def contact_inbox
    @conversation.contact_inbox
  end

  def events
    WhatsappServiceWindowEvent.where(inbox_id: inbox.id)
  end

  # Nil: the event came without its time and the Super Admin chose to ignore those. A clock ahead of ours must not
  # open a window longer than the real one, so the future becomes now.
  def event_time(value, arrived_at: Time.current)
    return [value, Time.current].min if value.present?

    @settings.ignore_events_without_time? ? nil : arrived_at
  end

  def apply(type, at, skip_message: nil)
    previous = @window.last_customer_window_activity_at || last_message_at(skip_message)
    return older_event(type, previous) if previous && at <= previous

    action = open_at?(at, previous) ? 'renews' : 'opens'
    return ['none', blocked_reason(type)] unless @settings.applies?(type, action)

    @window.update!(last_customer_window_activity_at: at, last_activity_type: type)
    [action == 'opens' ? 'opened' : 'renewed', "rule_#{type}"]
  end

  def open_at?(at, previous)
    previous.present? && at < previous + @settings.standard_duration
  end

  def blocked_reason(type)
    Whatsapp::ServiceWindow::Policy.allowed?(type) ? 'off_in_settings' : "blocked_#{Whatsapp::ServiceWindow::Policy.rule(type)[:basis]}"
  end

  # A contact that already talked to us and has no record yet. The window belongs to the contact and the number, so
  # the last message counts from any of their conversations.
  def last_message_at(skip_message)
    Message.incoming.where(account_id: @conversation.account_id, conversation_id: contact_inbox.conversations.select(:id))
           .where.not(id: skip_message&.id).maximum(:created_at)
  end

  # A late message arrives now but is from before: without a record, its arrival would open the window again, so the
  # last activity is kept. Any other event that moves nothing writes nothing.
  def older_event(type, previous)
    if type == 'customer_message' && @window.last_customer_window_activity_at.blank?
      @window.update!(last_customer_window_activity_at: previous, last_activity_type: type)
    end
    %w[none older_event]
  end

  def ad_interaction(key, at, referral)
    referral = referral.to_h.stringify_keys
    return unless referral['source_type'] == 'ad' || referral['ctwa_clid'].present?

    @window.update!(last_ad_interaction_at: [@window.last_ad_interaction_at, at].compact.max)
    log("ad:#{key}", 'ad_interaction', at, effect: 'none', reason: blocked_reason('ad_interaction'),
                                           details: { 'ad_id' => referral['source_id'], 'source_type' => referral['source_type'] }.compact)
  end

  def call_type(call)
    "#{call.direction}_call_#{call.answered_at.present? ? 'answered' : 'unanswered'}"
  end

  # The customer calling counts from the call, we calling counts from the moment the customer answered.
  def call_time(call)
    return call.answered_at || call.ended_at || call.created_at if call.outbound?

    Time.zone.at(call.details['started_at'].to_i) if call.details['started_at'].present?
  end

  def call_effect(call, type, at)
    return %w[none without_time] if at.blank?

    call_decided?(call) ? apply(type, at) : %w[none waiting_call]
  end

  # The call was already applied (it opens the window while it rings): now only its type and status change.
  def follow_call(event, type, status)
    @window.update!(last_activity_type: type) if @window.last_customer_window_activity_at == event.occurred_at
    event.update!(event_type: type, status: status, reason: event.effect == 'none' ? event.reason : "rule_#{type}")
  end

  # While it rings nobody knows yet which rule is valid, unless both give the same result.
  def call_decided?(call)
    return true if call.answered_at.present? || call.ended?

    call.inbound? && WhatsappServiceWindowEvent::INBOUND_CALL_TYPES.all? do |type|
      @settings.applies?(type, 'opens') && @settings.applies?(type, 'renews')
    end
  end

  def same_window?(meta_id, at)
    return false if @window.free_entry_point_started_at.blank?
    return true if meta_id.present? && meta_id == @window.free_entry_point_meta_id
    return false if meta_id.present? && @window.free_entry_point_meta_id.present?

    at < @window.free_entry_point_expires_at
  end

  def complete_free_entry_point(expires_at, meta_id)
    @window.free_entry_point_meta_id ||= meta_id
    @window.assign_attributes(free_entry_point_expires_at: expires_at, free_entry_point_expiry_from_meta: true) if expires_at.present?
    @window.save!
  end

  def start_free_entry_point(at, expires_at, meta_id)
    return if @window.free_entry_point_started_at&.>(at)

    @window.update!(free_entry_point_started_at: at, free_entry_point_meta_id: meta_id,
                    free_entry_point_expires_at: expires_at || (at + @settings.free_entry_point_duration),
                    free_entry_point_expiry_from_meta: expires_at.present?)
    log("free_entry_point:#{meta_id || at.to_i}", 'free_entry_point', at, effect: 'none', reason: 'billing_only')
  end

  # attributes: effect and reason always, the rest when the event has it
  def log(key, type, at, **attributes)
    event = events.find_or_initialize_by(event_key: key)
    return if event.persisted? && event.reason != 'waiting_call'

    event.update!(account_id: @conversation.account_id, contact_inbox: contact_inbox, conversation: @conversation,
                  event_type: type, occurred_at: at, **attributes)
  end
end
