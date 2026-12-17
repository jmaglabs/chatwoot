# == Schema Information
#
# Table name: conversation_reads
#
#  id              :bigint           not null, primary key
#  read_at         :datetime         not null
#  created_at      :datetime         not null
#  account_id      :bigint           not null
#  conversation_id :bigint           not null
#  user_id         :bigint           not null
#
# Indexes
#
#  index_conversation_reads_on_account_id_and_read_at  (account_id,read_at)
#  index_conversation_reads_on_conversation_user_read  (conversation_id,user_id,read_at)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id) ON DELETE => cascade
#

# An agent opened the conversation at read_at and saw every message created
# until then. Written by Conversations::ReadTracker.
class ConversationRead < ApplicationRecord
  belongs_to :account
  belongs_to :conversation
  belongs_to :user

  validates :read_at, presence: true
end
