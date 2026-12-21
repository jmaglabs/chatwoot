# History of what happened to a WhatsApp service window and which rule decided.
# Kept: calls, ad interactions, Free Entry Points and the customer messages that opened a window.
# Not kept: simple renewals (the window has the last one) and company messages, which never change it.
# == Schema Information
#
# Table name: whatsapp_service_window_events
#
#  id               :bigint           not null, primary key
#  details          :jsonb            not null
#  direction        :string(10)
#  effect           :string(10)       not null
#  event_key        :string           not null
#  event_type       :string(40)       not null
#  occurred_at      :datetime         not null
#  reason           :string(40)       not null
#  status           :string(20)
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  account_id       :bigint           not null
#  contact_inbox_id :bigint           not null
#  conversation_id  :bigint
#  inbox_id         :bigint           not null
#
# Indexes
#
#  idx_on_contact_inbox_id_occurred_at_88979b3c56                  (contact_inbox_id,occurred_at)
#  idx_on_event_type_occurred_at_189e8c93b7                        (event_type,occurred_at)
#  index_whatsapp_service_window_events_on_account_id              (account_id)
#  index_whatsapp_service_window_events_on_conversation_id         (conversation_id)
#  index_whatsapp_service_window_events_on_inbox_id_and_event_key  (inbox_id,event_key) UNIQUE
#  index_whatsapp_service_window_events_on_occurred_at             (occurred_at)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (contact_inbox_id => contact_inboxes.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => nullify
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#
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
