# == Schema Information
#
# Table name: crm_contact_memory_reads
#
#  id              :bigint           not null, primary key
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  conversation_id :bigint           not null
#  last_message_id :bigint           not null
#
# Indexes
#
#  index_crm_contact_memory_reads_on_account_id       (account_id)
#  index_crm_contact_memory_reads_on_conversation_id  (conversation_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#
# How far the AI read a conversation for the memory of its contact (Crm::Ai::ContactMemoryReading).
class CrmContactMemoryRead < ApplicationRecord
  belongs_to :account
  belongs_to :conversation

  # The last message read of the conversation, 0 when it was never read.
  def self.last_id(conversation)
    where(conversation_id: conversation.id).pick(:last_message_id).to_i
  end

  # One row per conversation. upsert: two readings never collide.
  def self.mark!(conversation, last_message_id)
    now = Time.current
    row = { account_id: conversation.account_id, conversation_id: conversation.id, last_message_id: last_message_id, created_at: now,
            updated_at: now }
    upsert(row, unique_by: :conversation_id, update_only: %i[last_message_id]) # rubocop:disable Rails/SkipsModelValidations
  end
end
