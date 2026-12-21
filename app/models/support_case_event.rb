# One step in the history of a case (see Crm::SupportCases): what the team
# decided, what the AI told the customer because of it, and what the customer
# answered. Steps that send something to the customer carry a delivery status:
# pending (the AI is writing it), queued (waiting in Crm::Outbound), sent,
# partial (only some bubbles went out) or not_sent, with the reason.
class SupportCaseEvent < ApplicationRecord
  DONE = 'done'.freeze
  ASK_CUSTOMER = 'ask_customer'.freeze
  ESCALATE = 'escalate'.freeze
  CLOSE = 'close'.freeze
  CUSTOMER_ANSWERED = 'customer_answered'.freeze
  STOPPED_WAITING = 'stopped_waiting'.freeze
  # Something new the customer asked or told while the case was open, written down by the AI.
  CUSTOMER_ADDED = 'customer_added'.freeze

  OUTCOMES = [DONE, ASK_CUSTOMER, ESCALATE, CLOSE].freeze
  KINDS = (OUTCOMES + [CUSTOMER_ANSWERED, STOPPED_WAITING, CUSTOMER_ADDED]).freeze
  DELIVERY_STATUSES = %w[pending queued sent partial not_sent].freeze
  # A worker that died between two steps leaves the event waiting: after this
  # long without news it may be sent again.
  STALE_AFTER = 10.minutes

  belongs_to :support_case
  belongs_to :user, optional: true
  belongs_to :message, optional: true

  validates :kind, inclusion: { in: KINDS }
  validates :content, length: { maximum: 4000 }
  validates :content, presence: true, unless: -> { kind == STOPPED_WAITING }
  validates :delivery_status, inclusion: { in: DELIVERY_STATUSES }, allow_nil: true
  validates :delivery_reason, length: { maximum: 60 }
  validates :request_token, length: { maximum: 64 }

  DELIVERY_STATUSES.each do |status|
    define_method(:"#{status}?") { delivery_status == status }
  end

  def escalation?
    kind == ESCALATE
  end

  def outbound_rows
    CrmOutboundMessage.where(source_type: Crm::SupportCases::OUTBOUND_SOURCE, source_id: id)
  end

  def stalled?
    return false unless updated_at < STALE_AFTER.ago

    pending? || (queued? && !outbound_rows.queued.exists?)
  end

  def scheduled_at
    outbound_rows.queued.minimum(:scheduled_at) if queued?
  end
end
