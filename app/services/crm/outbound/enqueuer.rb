# Backs Crm::Outbound.enqueue: bubbles + schedule + queue rows + delivery jobs.
class Crm::Outbound::Enqueuer
  def initialize(conversation:, content:, source_type:, source_id: nil, sender: nil)
    @conversation = conversation
    @content = content
    @source_type = source_type.to_s
    @source_id = source_id
    @sender = sender
  end

  def perform
    raise ArgumentError, "Unknown source_type: #{@source_type.inspect}" unless CrmOutboundMessage::SOURCE_TYPES.include?(@source_type)
    raise ArgumentError, 'conversation is required' if @conversation.blank?

    bubbles = Crm::Outbound::BubbleSplitter.call(@content, guard&.max_bubble_chars)
    return [] if bubbles.empty?

    rows = CrmOutboundMessage.transaction { create_rows(bubbles) }
    rows.each { |row| Crm::OutboundDeliveryJob.set(wait_until: row.scheduled_at).perform_later(row.id) }
    rows
  end

  private

  def guard
    return @guard if defined?(@guard)

    @guard = CrmSendGuard.find_by(inbox_id: @conversation.inbox_id)
  end

  def create_rows(bubbles)
    times = schedule(bubbles.size)
    bubbles.each_with_index.map do |text, index|
      CrmOutboundMessage.create!(
        account_id: @conversation.account_id,
        inbox_id: @conversation.inbox_id,
        conversation: @conversation,
        sender: @sender,
        content: text,
        bubble_index: index,
        source_type: @source_type,
        source_id: @source_id,
        scheduled_at: times[index]
      )
    end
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
