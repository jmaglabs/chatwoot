# A conversation the AI agent passed to a human. While a handoff is open or
# acknowledged the AI stays quiet in that conversation; released gives it back.
#
# Open handoffs are the alerts of Atendimento: someone must look at
# the conversation. A person attends it (button "Assumir" or a public reply),
# which acknowledges it; the AI stays quiet until it is released.
# == Schema Information
#
# Table name: crm_ai_handoffs
#
#  id                 :bigint           not null, primary key
#  acknowledged_at    :datetime
#  pending_question   :string(160)
#  reason             :string(30)       not null
#  released_at        :datetime
#  status             :string(20)       default("open"), not null
#  summary            :text
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  account_id         :bigint           not null
#  acknowledged_by_id :bigint
#  conversation_id    :bigint           not null
#  crm_ai_agent_id    :bigint
#  released_by_id     :bigint
#
# Indexes
#
#  index_crm_ai_handoffs_on_account_id_and_status_and_created_at  (account_id,status,created_at)
#  index_crm_ai_handoffs_on_conversation_id                       (conversation_id)
#  index_crm_ai_handoffs_on_crm_ai_agent_id                       (crm_ai_agent_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#
class CrmAiHandoff < ApplicationRecord
  CABLE_EVENT = 'crm.ai_handoff.updated'.freeze
  REASONS = %w[requested_by_ai customer_asked ai_unavailable reply_limit manual followup case_escalated audio_unread
               photo_unread tool_failed chatbot].freeze
  # A chatbot passes conversations on as part of its flow: the AI reports leave it out.
  AI_REASONS = (REASONS - %w[chatbot]).freeze
  STATUSES = %w[open acknowledged released].freeze
  PAUSED_STATUSES = %w[open acknowledged].freeze
  MAX_SUMMARY = 2_000

  belongs_to :account
  belongs_to :conversation
  belongs_to :crm_ai_agent, optional: true
  belongs_to :acknowledged_by, class_name: 'User', optional: true
  belongs_to :released_by, class_name: 'User', optional: true

  validates :reason, inclusion: { in: REASONS }
  validates :status, inclusion: { in: STATUSES }

  before_validation { self.summary = summary.to_s.strip.truncate(MAX_SUMMARY).presence }

  scope :paused, -> { where(status: PAUSED_STATUSES) }
  scope :alerts, -> { where(status: 'open') }
  scope :by_ai, -> { where(reason: AI_REASONS) }
  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  def self.paused_for?(conversation)
    paused.exists?(conversation_id: conversation.id)
  end

  after_commit :broadcast_alert, on: [:create, :update]

  def release!(user = nil)
    # A person had it since: the router may choose the agent again.
    CrmAiConversationAgent.where(conversation_id: conversation_id).update_all(passed_on_purpose: false) # rubocop:disable Rails/SkipsModelValidations
    update!(status: 'released', released_by: user, released_at: Time.current)
  end

  # Marks the alert as attended. Only open handoffs change: the first person
  # who attends stays on record.
  def acknowledge!(user = nil)
    return false unless status == 'open'

    update!(status: 'acknowledged', acknowledged_by: user, acknowledged_at: Time.current)
  end

  def push_event_data
    { id: id, status: status, reason: reason, conversation_id: conversation.display_id,
      contact_name: conversation.contact&.name, inbox_name: conversation.inbox&.name }
  end

  private

  # People who can see the conversation get the change live (sidebar count,
  # alerts page and a toast for a new alert): administrators and inbox members.
  def broadcast_alert
    return if conversation.nil?

    tokens = (conversation.inbox.members.pluck(:pubsub_token) + account.administrators.pluck(:pubsub_token)).compact.uniq
    return if tokens.empty?

    payload = { account_id: account_id, created: previously_new_record?, handoff: push_event_data }
    ActionCableBroadcastJob.perform_later(tokens, CABLE_EVENT, payload)
  end
end
