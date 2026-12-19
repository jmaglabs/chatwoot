# One conversation going through a chatbot. `state` keeps only where it is
# (block, phase, attempts), never what the customer wrote. At most one run per
# conversation is waiting (unique index).
class CrmChatbotRun < ApplicationRecord
  belongs_to :account
  belongs_to :chatbot, class_name: 'CrmChatbot', inverse_of: :runs
  # An old version can be cleaned up after the run ended.
  belongs_to :version, class_name: 'CrmChatbotVersion', optional: true
  belongs_to :conversation

  # waiting: the customer's answer or a pause. The others are how it ended.
  enum :status, { waiting: 0, completed: 1, to_ai: 2, to_human: 3, cancelled: 4, failed: 5 }

  scope :active, -> { waiting }
  scope :due, ->(now = Time.current) { waiting.where(wake_at: ..now) }

  def self.ai_in_charge?(conversation)
    exists?(conversation_id: conversation.id, ai_in_charge: true)
  end

  # Crm::Followups::ActionExecutor acts on behalf of `flow`.
  def flow
    chatbot
  end

  def active?
    waiting?
  end
end
