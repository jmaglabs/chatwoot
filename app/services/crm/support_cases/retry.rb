# Tries again to tell the customer what the team already answered: a new step
# with the same text, so the history keeps the attempt that failed. Only the
# last step, only when it really did not go out, and once per click.
class Crm::SupportCases::Retry
  def initialize(support_case:, user:)
    @case = support_case
    @user = user
  end

  # The step that may be sent again, or nil.
  def self.retryable(support_case)
    event = support_case.events.to_a.last
    event if event && !event.escalation? && support_case.resolved_at.nil? && (event.not_sent? || event.stalled?)
  end

  def perform
    @case.with_lock do
      @case.events.reset
      event = self.class.retryable(@case)
      next if event.nil? || already_out?(event)

      block = Crm::SupportCases.delivery_block(@case.conversation)
      raise Crm::SupportCases::Reply::Refused, block if block

      event.update!(delivery_status: 'not_sent', delivery_reason: Crm::SupportCases::AI_UNAVAILABLE) unless event.not_sent?
      @copy = @case.events.create!(kind: event.kind, content: event.content, customer_text: event.customer_text, user: @user,
                                   delivery_status: 'pending')
      @case.update!(waiting_on: SupportCase::WAITING_DELIVERY, attention: nil)
    end
    Crm::SupportCases::ReplyJob.perform_later(@copy.id) if @copy
    @case
  end

  private

  # A message the channel had refused may have gone out later, sent again from
  # the conversation; a worker may have died right after sending.
  def already_out?(event)
    Crm::SupportCases::DeliveryResult.new(event).settle
    event.sent? || event.partial?
  end
end
