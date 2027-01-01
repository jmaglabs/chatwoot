# The single gateway for every AUTOMATED message sent to a customer (follow-ups,
# AI agents, campaigns, lead sources). It applies the inbox safety brakes
# (CrmSendGuard) and the maximum bubble size. Messages typed by a human agent
# never go through here.
#
#   Crm::Outbound.enqueue(conversation: conversation, content: 'Oi!', source_type: 'followup', source_id: run.id)
#   # => [#<CrmOutboundMessage status: "queued" ...>, ...] one row per bubble, in order
#
#   Crm::Outbound.cancel(source_type: 'followup', source_id: run.id)
#   # => number of queued bubbles cancelled
module Crm::Outbound
  SOURCE_TYPES = CrmOutboundMessage::SOURCE_TYPES

  class << self
    # Splits `content` into bubbles, finds when each may go out, saves them in
    # the queue and schedules their delivery. Returns the queued rows in bubble
    # order (an empty array when the content is blank). Raises ArgumentError for
    # an unknown source_type.
    #
    # When the account is paused or the contact opted out (Crm::SendStop) the
    # rows are saved as `skipped` with error_code `account_paused` /
    # `contact_opted_out` (campaigns: also `marketing_opted_out`) and nothing is scheduled: check `rows.all?(&:skipped?)`.
    #
    # payload: what the message has besides its text (content_type and items of
    # a menu). It goes with the last bubble.
    # machine_written: true when an AI wrote the text, so its variables are not filled.
    def enqueue(conversation:, content:, source_type:, **)
      Crm::Outbound::Enqueuer.new(
        conversation: conversation, content: content, source_type: source_type, **
      ).perform
    end

    # Cancels the bubbles of a source that are still waiting. Pass
    # `conversation:` to cancel only the ones of that conversation. Returns how
    # many were cancelled.
    def cancel(source_type:, source_id:, conversation: nil)
      rows = CrmOutboundMessage.queued.where(source_type: source_type.to_s, source_id: source_id)
      rows = rows.where(conversation_id: conversation.id) if conversation
      rows.update_all(status: CrmOutboundMessage.statuses[:cancelled], updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    end
  end
end
