# Backs Crm::Outbound.enqueue: bubbles + schedule + queue rows + delivery jobs.
class Crm::Outbound::Enqueuer
  # Instagram refuses a longer text (1000 bytes, with some room for the links).
  MAX_BYTES = { 'Channel::Instagram' => 950 }.freeze

  # options: source_id, sender, payload, machine_written (see Crm::Outbound.enqueue)
  def initialize(conversation:, content:, source_type:, **options)
    options.assert_valid_keys(:source_id, :sender, :payload, :machine_written)
    @conversation = conversation
    @content = content
    @source_type = source_type.to_s
    @source_id = options[:source_id]
    @sender = options[:sender]
    @payload = (options[:payload] || {}).deep_stringify_keys
    # Every bubble carries it, not only the last one.
    @marks = options[:machine_written] ? { 'machine_written' => true } : {}
  end

  def perform
    raise ArgumentError, "Unknown source_type: #{@source_type.inspect}" unless CrmOutboundMessage::SOURCE_TYPES.include?(@source_type)
    raise ArgumentError, 'conversation is required' if @conversation.blank?

    bubbles = self.bubbles
    return [] if bubbles.empty?

    stop_reason = Crm::SendStop.blocked_reason(@conversation, marketing: Crm::SendStop.marketing?(@source_type, @source_id))
    @last_index = bubbles.size - 1
    return create_skipped_rows(bubbles, stop_reason) if stop_reason

    rows = CrmOutboundMessage.transaction { create_rows(bubbles) }
    rows.each { |row| Crm::OutboundDeliveryJob.set(wait_until: row.scheduled_at).perform_later(row.id) }
    rows
  end

  private

  # A WhatsApp template goes as it is, in one bubble, and so does a voice message with its text.
  # A file goes even without text.
  def bubbles
    return [@content.to_s] if @payload.key?('template_params') || voice_message?

    bubbles = Crm::Outbound::BubbleSplitter.call(@content, guard&.max_bubble_chars, max_bytes: MAX_BYTES[@conversation.inbox.channel_type])
    bubbles.empty? && @payload.key?('attachment') ? [''] : bubbles
  end

  def voice_message?
    @payload['attachment'].is_a?(Hash) && @payload['attachment']['voice'] == true
  end

  def guard
    return @guard if defined?(@guard)

    @guard = CrmSendGuard.find_by(inbox_id: @conversation.inbox_id)
  end

  def create_rows(bubbles)
    times = schedule(bubbles.size)
    bubbles.each_with_index.map do |text, index|
      CrmOutboundMessage.create!(row_attributes(text, index).merge(scheduled_at: times[index]))
    end
  end

  # Account paused or contact opted out (Crm::SendStop): the bubbles are kept
  # as `skipped` with the reason, so the caller and the queue screen can see
  # why nothing went out. No delivery job, no guard lock, and they never count
  # towards the inbox caps. They are not sent later, even if the pause is lifted.
  def create_skipped_rows(bubbles, reason)
    now = Time.current
    CrmOutboundMessage.transaction do
      bubbles.each_with_index.map do |text, index|
        CrmOutboundMessage.create!(row_attributes(text, index).merge(scheduled_at: now, status: :skipped, error_code: reason))
      end
    end
  end

  def row_attributes(text, index)
    {
      account_id: @conversation.account_id,
      inbox_id: @conversation.inbox_id,
      conversation: @conversation,
      sender: @sender,
      content: text,
      bubble_index: index,
      payload: (index == @last_index ? @payload : {}).merge(@marks),
      source_type: @source_type,
      source_id: @source_id
    }
  end

  # Without an enabled guard every bubble is due now; the delivery job keeps
  # them in order. With a guard, its row lock makes concurrent enqueues of the
  # same inbox plan one after the other.
  def schedule(count)
    now = Time.current
    return Array.new(count, now) unless guard&.enabled?

    guard.lock!
    return Array.new(count, now) unless guard.enabled?

    Crm::Outbound::Scheduler.new(guard, now: now).plan(count)
  end
end
