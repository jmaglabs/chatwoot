# == Schema Information
#
# Table name: crm_ai_learning_reads
#
#  id              :bigint           not null, primary key
#  read_at         :datetime         not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  conversation_id :bigint           not null
#  last_message_id :bigint
#
# Indexes
#
#  index_crm_ai_learning_reads_on_account_read_at  (account_id,read_at)
#  index_crm_ai_learning_reads_on_conversation_id  (conversation_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#
# A conversation the Curador de conhecimento already read ("Aprender com as conversas").
# It is read again only after a newer activity (last_activity_at after read_at).
class CrmAiLearningRead < ApplicationRecord
  belongs_to :account
  belongs_to :conversation

  validates :read_at, presence: true

  # Remembers that the conversation was read now (one row per conversation).
  # upsert: one query, and two readings of the same conversation never collide.
  def self.mark!(conversation, last_message_id: nil)
    now = Time.current
    row = { account_id: conversation.account_id, conversation_id: conversation.id, read_at: now, last_message_id: last_message_id,
            created_at: now, updated_at: now }
    upsert(row, unique_by: :conversation_id, update_only: %i[read_at last_message_id]) # rubocop:disable Rails/SkipsModelValidations
  end

  # Conversations read after their last activity: nothing new to learn from them.
  def self.unchanged_conversation_ids(account)
    joins(:conversation).where(account_id: account.id)
                        .where('crm_ai_learning_reads.read_at >= conversations.last_activity_at')
                        .select(:conversation_id)
  end
end
