# Moves a live "Ligação (Twilio)" call to another agent of the same inbox. Never dials an outside number.
#
#   transfer = TwilioVoice::Transfer.new(call)
#   transfer.targets(user)               agents who can receive it (online and not on a call)
#   transfer.start!(from: ana, to: bia)  the customer hears hold music in a new conference; Bia's browser rings
#   transfer.accept!(bia)                Bia's browser connects (TwilioVoice::Connect)
#   transfer.joined!(call_sid)           Bia is in the conference: the call is hers now
#   transfer.give_back!(id)              Bia declined or did not answer: the call rings for Ana again;
#                                        if Ana does not answer either, the customer hears a message and it ends
#
# The call stays `in_progress` (one call in the report, talk time keeps counting). The pending transfer is in
# details['transfer'] (id, from, to, state ringing|accepting, at, returned, declined) and the agent only changes once the
# new one joins; details['handoffs'] keeps who passed it to whom.
class TwilioVoice::Transfer
  class Blocked < StandardError
    attr_reader :reason

    def initialize(reason)
      super(reason)
      @reason = reason
    end
  end

  def initialize(call)
    @call = call
  end

  def targets(user)
    users = candidates.where.not(id: user.id).includes(avatar_attachment: :blob).to_a
    busy = busy_ids(users.map(&:id))
    rows = users.map do |agent|
      { id: agent.id, name: agent.available_name, thumbnail: agent.avatar_url, busy: busy.include?(agent.id),
        availability_status: availability_of(agent.id) }
    end
    rows.sort_by { |row| [available?(row) ? 0 : 1, row[:name].to_s.downcase, row[:id]] }
  end

  def start!(from:, to:)
    reason = blocked_reason(from, to)
    raise Blocked, reason if reason

    previous = begin!(from, to)
    move_customer!(previous)
    ring!
  end

  def accept!(user)
    accepted = @call.with_lock do
      next false unless @call.transfer_ringing_for?(user)

      store!(@call.transfer.merge('state' => 'accepting', 'at' => now))
    end
    return false unless accepted

    expire_in(TwilioVoiceCall::ACCEPT_WINDOW)
    TwilioVoice::Notifier.new(@call).updated!
    true
  end

  def joined!(call_sid)
    @call.with_lock do
      transfer = @call.transfer
      next false unless transfer && transfer['state'] == 'accepting' && @call.details['agent_call_sid'] == call_sid

      handoffs = @call.details.fetch('handoffs', [])
      handoffs += [{ 'from' => @call.agent_id, 'to' => transfer['to'], 'at' => now }] if transfer['to'] != @call.agent_id
      @call.update!(agent_id: transfer['to'], details: @call.details.except('transfer').merge('handoffs' => handoffs))
    end
  end

  # `declined`: the chosen agent refused it, instead of not answering or failing to connect.
  # `state` is the one the caller saw: a timeout of the ringing must not undo an accepted transfer.
  def give_back!(transfer_id, state: nil, declined: false)
    outcome = @call.with_lock do
      transfer = @call.transfer.to_h
      next if transfer['id'] != transfer_id || (state && transfer['state'] != state)
      next :nobody unless can_return?(transfer)

      hand_back!(transfer, declined)
      :returned
    end
    ring_back! if outcome == :returned
    end_unanswered! if outcome == :nobody
    outcome
  end

  private

  def blocked_reason(from, to)
    return 'not_transferable' unless @call.transferable_by?(from)
    return 'not_inbox_member' if to.blank? || to.id == from.id || candidates.where(id: to.id).empty?
    return 'agent_unavailable' unless availability_of(to.id) == 'online'

    'agent_busy' if busy_ids([to.id]).any?
  end

  def can_return?(transfer)
    !transfer['returned'] && candidates.exists?(id: transfer['from'])
  end

  def availability_of(user_id)
    @availability ||= OnlineStatusTracker.get_available_users(@call.account_id)
    @availability[user_id.to_s] || 'offline'
  end

  # Who can open the calls of this inbox: its members and the account administrators.
  def candidates
    members = @call.inbox.inbox_members.select(:user_id)
    people = @call.account.account_users
    User.where(id: people.where(user_id: members).or(people.administrator).select(:user_id))
  end

  # On a call (Twilio or WhatsApp), or with another transfer ringing for them.
  def busy_ids(user_ids)
    on_call = [TwilioVoiceCall, WhatsappVoiceCall].flat_map { |model| model.live.where(agent_id: user_ids).pluck(:agent_id) }
    receiving = TwilioVoiceCall.live.transferring_to(user_ids).pluck(Arel.sql("details->'transfer'->>'to'")).map(&:to_i)
    (on_call + receiving).uniq
  end

  def available?(row)
    row[:availability_status] == 'online' && !row[:busy]
  end

  # The new conference is saved before Twilio moves the customer, so the end of the old one is ignored
  # (TwilioVoice::StatusUpdate). Returns what to restore if Twilio refuses.
  def begin!(from, to)
    @call.with_lock do
      raise Blocked, 'not_transferable' unless @call.transferable_by?(from)

      previous = { details: @call.details.slice('agent_call_sid', 'in_conference'), conference_name: new_conference! }
      store!(pending(from: from.id, to: to.id), 'in_conference' => true)
      previous
    end
  end

  # Returns the old name; the caller saves the call.
  def new_conference!
    old_name = @call.conference_name
    @call.conference_name = "cw-#{SecureRandom.hex(12)}"
    old_name
  end

  def customer_moved?
    @call.channel.rest_client.calls(@call.customer_call_sid).update(twiml: TwilioVoice::Twiml.customer_waits(@call))
    true
  rescue Twilio::REST::TwilioError, Faraday::Error => e
    Rails.logger.warn("[TWILIO_VOICE] transfer failed call_id=#{@call.id}: #{e.message}")
    false
  end

  # If the chosen agent's browser was already connecting, the customer also changes conference: that browser
  # could still join the old one late, and leaving it would end the call.
  def hand_back!(transfer, declined)
    @left_conference = @call.details['agent_call_sid'].present? ? new_conference! : nil
    store!(pending(from: transfer['to'], to: transfer['from'], returned: true).merge('declined' => declined))
  end

  # When Twilio refuses the move, the customer is still in the old conference, so the call rings there,
  # unless it was refused because the customer hung up meanwhile.
  def ring_back!
    @call.with_lock { @call.update!(conference_name: @left_conference) } if @left_conference && !customer_moved?
    ring! if @call.transfer
  end

  def move_customer!(previous)
    return if customer_moved?

    @call.with_lock do
      details = @call.details.except('transfer', 'in_conference').merge(previous[:details])
      @call.update!(conference_name: previous[:conference_name], details: details)
    end
    raise Blocked, 'twilio_error'
  end

  def ring!
    expire_in(@call.channel.ring_seconds.seconds)
    TwilioVoice::Notifier.new(@call).transfer_ringing!
  end

  def expire_in(wait)
    transfer = @call.transfer
    TwilioVoice::TransferTimeoutJob.set(wait: wait).perform_later(@call.id, transfer['id'], transfer['state'])
  end

  def end_unanswered!
    return unless @call.finish!(status: 'completed')

    begin
      message = TwilioVoice::Twiml.unavailable(TwilioVoice::Notifier.new(@call).locale)
      @call.channel.rest_client.calls(@call.customer_call_sid).update(twiml: message)
    rescue Twilio::REST::TwilioError, Faraday::Error => e
      Rails.logger.warn("[TWILIO_VOICE] transfer hang-up failed call_id=#{@call.id}: #{e.message}")
    end
    TwilioVoice::Notifier.new(@call).updated!
  end

  def pending(from:, to:, returned: false)
    { 'id' => SecureRandom.hex(8), 'from' => from, 'to' => to, 'state' => 'ringing', 'at' => now, 'returned' => returned }
  end

  def store!(transfer, extra = {})
    details = transfer['state'] == 'ringing' ? @call.details.except('agent_call_sid') : @call.details
    @call.update!(details: details.merge(extra, 'transfer' => transfer))
  end

  def now
    Time.current.to_i
  end
end
