# History of what happened to a WhatsApp service window and which rule decided.
# Kept: calls, ad interactions, Free Entry Points and the customer messages that opened a window.
# Not kept: simple renewals (the window has the last one) and company messages, which never change it.
class WhatsappServiceWindowEvent < ApplicationRecord
  EFFECTS = %w[opened renewed none].freeze
  INBOUND_CALL_TYPES = %w[inbound_call_answered inbound_call_unanswered].freeze
  CALL_TYPES = [*INBOUND_CALL_TYPES, 'outbound_call_answered', 'outbound_call_unanswered'].freeze

  belongs_to :account
  belongs_to :inbox
  belongs_to :contact_inbox
  belongs_to :conversation, optional: true

  # One per event_key in the inbox (unique index): a webhook that comes twice is the same event.
  validates :event_key, :event_type, :occurred_at, :reason, presence: true
  validates :effect, inclusion: { in: EFFECTS }

  scope :calls, -> { where(event_type: CALL_TYPES) }
  scope :recent, -> { order(occurred_at: :desc, id: :desc) }
end
