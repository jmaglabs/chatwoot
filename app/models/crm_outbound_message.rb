# == Schema Information
#
# Table name: crm_outbound_messages
#
#  id              :bigint           not null, primary key
#  bubble_index    :integer          default(0), not null
#  content         :text             not null
#  error_code      :string(60)
#  payload         :jsonb            not null
#  scheduled_at    :datetime         not null
#  sender_type     :string
#  sent_at         :datetime
#  source_type     :string(30)       not null
#  status          :integer          default("queued"), not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  conversation_id :bigint           not null
#  inbox_id        :bigint           not null
#  message_id      :bigint
#  sender_id       :bigint
#  source_id       :bigint
#
# Indexes
#
#  index_crm_outbound_messages_on_account_id                         (account_id)
#  index_crm_outbound_messages_on_conversation_id                    (conversation_id)
#  index_crm_outbound_messages_on_inbox_id_and_status_and_sent_at    (inbox_id,status,sent_at)
#  index_crm_outbound_messages_on_message_id                         (message_id)
#  index_crm_outbound_messages_on_source_type_and_source_id          (source_type,source_id)
#  index_crm_outbound_messages_on_status_and_scheduled_at            (status,scheduled_at)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#  fk_rails_...  (message_id => messages.id) ON DELETE => nullify
#

# One bubble of an automated outbound message waiting for (or done with) its
# turn in the inbox queue. Rows are written by Crm::Outbound.enqueue and
# delivered by Crm::OutboundDeliveryJob.
class CrmOutboundMessage < ApplicationRecord
  SOURCE_TYPES = %w[followup ai_agent ai_handoff ai_router ai_closed ai_case campaign lead_source chatbot test ai_team instagram_comment].freeze

  belongs_to :account
  belongs_to :inbox
  belongs_to :conversation
  belongs_to :sender, polymorphic: true, optional: true
  belongs_to :message, optional: true

  enum :status, { queued: 0, sent: 1, cancelled: 2, failed: 3, skipped: 4 }

  # A file (payload attachment) may go without text.
  validates :content, presence: true, unless: -> { payload.is_a?(Hash) && payload['attachment'].present? }
  validates :source_type, inclusion: { in: SOURCE_TYPES }
  validates :scheduled_at, presence: true
  validates :error_code, length: { maximum: 60 }

  # Rows that use up the inbox budget: already sent or still waiting.
  scope :counting, -> { where(status: [:sent, :queued]) }
  # Bubbles of a paused follow-up: they stay in the queue, but never go out nor
  # hold the other bubbles of the conversation until it is resumed.
  scope :not_held, lambda {
    where.not(source_type: 'followup').or(where.not(source_id: CrmFollowupRun.where.not(paused_at: nil).select(:id)))
  }
  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  def held?
    queued? && source_type == 'followup' && CrmFollowupRun.active.where(id: source_id).where.not(paused_at: nil).exists?
  end

  # When this row was (or will be) sent: sent_at once sent, scheduled_at while queued.
  def effective_time
    sent? ? sent_at : scheduled_at
  end
end
