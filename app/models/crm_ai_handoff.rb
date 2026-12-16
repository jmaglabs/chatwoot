# A conversation the AI agent passed to a human. While a handoff is open or
# acknowledged the AI stays quiet in that conversation; released gives it back.
class CrmAiHandoff < ApplicationRecord
  REASONS = %w[requested_by_ai customer_asked ai_unavailable reply_limit manual].freeze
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
  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  def self.paused_for?(conversation)
    paused.exists?(conversation_id: conversation.id)
  end

  def release!(user = nil)
    update!(status: 'released', released_by: user, released_at: Time.current)
  end
end
