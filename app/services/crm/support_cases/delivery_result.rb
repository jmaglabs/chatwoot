# How the message of a case step ended, and what the case does about it:
# - sent: done closes the case, ask_customer waits for the customer;
# - not_sent, or partial (only some bubbles arrived): the case goes back to
#   "Novos" with the reason and a private note in the conversation, so nobody
#   believes the customer was told.
# Always under the case lock.
class Crm::SupportCases::DeliveryResult
  def initialize(event)
    @event = event
    @case = event.support_case
  end

  # Reads the outbound rows of the step. Does nothing while a bubble waits.
  def sync
    @case.with_lock { settle if @event.reload.queued? }
  end

  # The channel refused a bubble after it went out. Only the last step counts.
  def channel_rejected
    @case.with_lock do
      next unless (@event.reload.sent? || @event.partial?) && @case.events.maximum(:id) == @event.id

      settle
    end
  end

  # Call these two with the case locked.
  #
  # A refused message may have been sent again from the conversation since.
  def settle
    rows = @event.outbound_rows.includes(:message).order(:id).to_a
    return if rows.empty? || rows.any?(&:queued?)

    lost = rows.reject { |row| arrived?(row) }
    return sent!(rows) if lost.empty?

    not_sent!(failure_reason(rows), status: lost.size < rows.size ? 'partial' : 'not_sent')
  end

  def not_sent!(reason, status: 'not_sent')
    return if @event.delivery_status == status && @event.delivery_reason == reason

    @event.update!(delivery_status: status, delivery_reason: reason)
    return refresh_screens if @event.escalation?

    @case.update!(waiting_on: nil, attention: SupportCase::NOT_SENT, resolved_at: nil, outcome: nil)
    add_note(reason)
  end

  private

  def arrived?(row)
    row.sent? && !row.message&.failed?
  end

  def failure_reason(rows)
    return Crm::SupportCases::CHANNEL_REJECTED if rows.any? { |row| row.sent? && row.message&.failed? }

    rows.filter_map(&:error_code).first || 'human_took_over'
  end

  def sent!(rows)
    @event.update!(delivery_status: 'sent', delivery_reason: nil, message_id: rows.last.message_id, delivered_at: rows.last.sent_at)
    advance_case
  end

  # A case closed by someone in the meantime stays closed.
  def advance_case
    return refresh_screens if @event.escalation? || @case.resolved_at?

    if @event.kind == SupportCaseEvent::ASK_CUSTOMER
      @case.update!(waiting_on: SupportCase::WAITING_CUSTOMER, attention: nil)
    else
      @case.update!(outcome: SupportCaseEvent::DONE, resolution: @event.content, resolved_at: Time.current,
                    resolved_by: @event.user, waiting_on: nil, attention: nil)
    end
  end

  # Open pages follow the changes of the case (SupportCase broadcasts them).
  def refresh_screens
    @case.touch # rubocop:disable Rails/SkipsModelValidations
  end

  def add_note(reason)
    conversation = @case.conversation
    sender = CrmAiAgent.for_conversation(conversation)&.agent_bot || @event.user
    return if sender.nil?

    locale = Crm::SupportCases.account_locale(conversation.account)
    text = I18n.t(@event.partial? ? 'partial_note' : 'not_sent_note', scope: 'crm_support_cases', locale: locale, title: @case.title,
                                                                      reason: Crm::SupportCases.reason_text(reason, locale: locale))
    Messages::MessageBuilder.new(sender, conversation, { content: text, private: true, message_type: :outgoing, machine_written: true }).perform
  end
end
