# One conversation going through a chatbot. `state` keeps only where it is
# (block, phase, attempts), never what the customer wrote. At most one run per
# conversation is waiting (unique index).
# == Schema Information
#
# Table name: crm_chatbot_runs
#
#  id              :bigint           not null, primary key
#  ai_in_charge    :boolean          default(FALSE), not null
#  end_reason      :string(60)
#  ended_at        :datetime
#  state           :jsonb            not null
#  status          :integer          default("waiting"), not null
#  wake_at         :datetime
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  chatbot_id      :bigint           not null
#  conversation_id :bigint           not null
#  last_message_id :bigint
#  version_id      :bigint
#
# Indexes
#
#  index_crm_chatbot_runs_on_account_id                      (account_id)
#  index_crm_chatbot_runs_on_chatbot_id_and_created_at       (chatbot_id,created_at)
#  index_crm_chatbot_runs_on_conversation_id_and_created_at  (conversation_id,created_at)
#  index_crm_chatbot_runs_on_status_and_wake_at              (status,wake_at)
#  index_crm_chatbot_runs_on_version_id                      (version_id)
#  index_crm_chatbot_runs_one_active_per_conversation        (conversation_id) UNIQUE WHERE (status = 0)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (chatbot_id => crm_chatbots.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#  fk_rails_...  (version_id => crm_chatbot_versions.id) ON DELETE => nullify
#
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
